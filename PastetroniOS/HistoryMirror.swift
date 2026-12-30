import CloudKit
import Observation
import SwiftData
import os

/// Keeps a copy of the history in iCloud on this device. The Macs own the history and its limits, so this
/// never changes anything in iCloud.
@Observable
final class HistoryMirror {
    enum Status: Equatable {
        /// iCloud has not answered yet.
        case loading
        case upToDate
        /// The user is not signed in to iCloud, or turned it off for PasteTron.
        case noAccount
        /// No Mac syncs its history.
        case syncOff
        case noConnection
        case failed(String)
    }

    private(set) var status = Status.loading
    /// Whether the user agreed to store a copy on this device.
    private(set) var hasStarted: Bool

    let container: ModelContainer
    @ObservationIgnored private let cloud: (any HistoryCloud)?
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "Pastetron", category: "mirror")
    private var context: ModelContext { container.mainContext }

    init(container: ModelContainer, cloud: (any HistoryCloud)?) throws {
        self.container = container
        self.cloud = cloud
        // Every change is saved together with the progress that belongs to it.
        container.mainContext.autosaveEnabled = false
        hasStarted = try container.mainContext.fetchCount(FetchDescriptor<MirrorProgress>()) > 0
        // Before the list appears, because time has passed since the app was last open.
        try enforceLimits()
    }

    /// The user agreed to store a copy on this device.
    func start() throws {
        guard !hasStarted else { return }
        context.insert(MirrorProgress())
        try save()
        hasStarted = true
    }

    /// Asks iCloud for changes right away and every 15 seconds, until the task is cancelled. That also stops
    /// a fetch, because the files can't be used any more soon after the device is locked.
    func refreshRegularly() async {
        while !Task.isCancelled {
            if hasStarted {
                let task = refreshTask()
                await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            }
            try? await Task.sleep(for: .seconds(15))
        }
    }

    /// Returns when the copy on this device is up to date, or the reason why it isn't is known.
    func refresh() async {
        if hasStarted { await refreshTask().value }
    }

    /// The refresh under way, or a new one. It is not part of the caller's task, because SwiftUI cancels
    /// that one when the list changes while the user pulls it down.
    private func refreshTask() -> Task<Void, Never> {
        if let refreshing, !refreshing.isCancelled { return refreshing }
        let task = Task {
            let status = await update()
            guard !Task.isCancelled else { return }
            self.status = status
            refreshing = nil
        }
        refreshing = task
        return task
    }

    private func update() async -> Status {
        do {
            try enforceLimits()
            guard let cloud else { return .failed(String(localized: "This build of PasteTron can't use iCloud.")) }
            return try await follow(cloud)
        } catch {
            // Whatever was not saved would otherwise be saved with the next change.
            context.rollback()
            guard !Task.isCancelled else { return status }
            logger.error("Could not update history: \(error)")
            if case CloudError.noConnection = CloudError.readable(error) { return .noConnection }
            if (error as? CKError)?.code == .accountTemporarilyUnavailable {
                return .failed(String(localized: "iCloud is temporarily unavailable. PasteTron will try again automatically."))
            }
            return .failed(error.localizedDescription)
        }
    }

    private func follow(_ cloud: any HistoryCloud) async throws -> Status {
        let account = try await cloud.account()
        try Task.checkCancellation()
        let progress = try progress()
        if account != progress.account {
            try erase(progress)
            progress.account = account
            try save()
        }
        guard account != nil else { return .noAccount }

        let state = try await cloud.loadState()
        try Task.checkCancellation()
        guard let state, let limits = state.limits else {
            // History was deleted from iCloud, or never was there.
            try erase(progress)
            try save()
            return .syncOff
        }
        if state.historyID != progress.historyID {
            try erase(progress)
            progress.historyID = state.historyID
        } else if let old = progress.limits, limits.days > old.days || limits.size > old.size {
            // Items that were deleted from this device may be within the limits again.
            try startOver(progress)
        }
        progress.limits = limits
        try save()

        do {
            try await fetchChanges(in: HistoryRecord.zoneID(of: state.historyID), from: cloud, progress: progress)
        } catch let error as CKError where error.code == .changeTokenExpired {
            try startOver(progress)
            try save()
            try await fetchChanges(in: HistoryRecord.zoneID(of: state.historyID), from: cloud, progress: progress)
        } catch let error as CKError where [.zoneNotFound, .userDeletedZone].contains(error.code) {
            // Deleted a moment ago, or a Mac that turns sync on has not created it yet. The next
            // refresh tells which.
            try Task.checkCancellation()
            try erase(progress)
            try save()
        }
        try enforceLimits()
        return .upToDate
    }

    private func fetchChanges(
        in zone: CKRecordZone.ID, from cloud: any HistoryCloud, progress: MirrorProgress
    ) async throws {
        while true {
            let changes = try await cloud.changes(in: zone, since: progress.changeToken)
            try Task.checkCancellation()
            for record in changes.records { try apply(record) }
            for id in changes.removed { try item(id.recordName).map(context.delete) }
            // Without the new token, the next refresh asks for the same items again.
            if changes.failure == nil { progress.changeToken = changes.token }
            try save()
            if let failure = changes.failure { throw failure }
            if changes.isLast { return }
        }
    }

    private func apply(_ record: CKRecord) throws {
        let id = record.recordID.recordName
        let existing = try item(id)
        switch HistoryRecord.change(in: record) {
        case .copied(let date, let source):
            if let existing {
                // The content of an item never changes.
                existing.copiedAt = date
                existing.source = source
                existing.cloudRecord = HistoryRecord.metadata(of: record)
                return
            }
            guard let content = HistoryRecord.content(of: record) else {
                logger.error("Received an item from iCloud without its content")
                return
            }
            let details = HistoryRecord.details(of: record)
            let item = ClipboardItem(content: content, sourceApp: nil, copiedAt: date)
            item.syncID = id
            item.source = source
            // The size in iCloud includes what was left out. Zero means that it is unknown.
            item.size = details.size ?? 0
            item.imageType = details.imageType
            item.preview = details.preview
            item.imageWidth = details.imageWidth
            item.imageHeight = details.imageHeight
            item.cloudRecord = HistoryRecord.metadata(of: record)
            item.isContentInCloud = true
            item.needsUpload = false
            context.insert(item)
        case .deleted:
            if let existing { context.delete(existing) }
        case nil:
            logger.error("Could not read an item from iCloud")
        }
    }

    /// Deletes items outside the limits from this device only. The Macs do the same in iCloud.
    private func enforceLimits() throws {
        guard let limits = try context.fetch(FetchDescriptor<MirrorProgress>()).first?.limits else { return }
        var newestFirst = FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.copiedAt, order: .reverse)])
        newestFirst.propertiesToFetch = [\.copiedAt, \.size]
        let outside = limits.itemsOutside(try context.fetch(newestFirst), now: .now)
        guard !outside.isEmpty else { return }
        outside.forEach(context.delete)
        try save()
    }

    /// Deletes everything from this device, because the history is gone or can't be used any more.
    private func erase(_ progress: MirrorProgress) throws {
        try startOver(progress)
        progress.historyID = nil
        progress.limits = nil
    }

    /// Makes the next fetch download everything again.
    private func startOver(_ progress: MirrorProgress) throws {
        try context.fetch(FetchDescriptor<ClipboardItem>()).forEach(context.delete)
        progress.changeToken = nil
        status = .loading
    }

    private func progress() throws -> MirrorProgress {
        if let progress = try context.fetch(FetchDescriptor<MirrorProgress>()).first { return progress }
        let progress = MirrorProgress()
        context.insert(progress)
        return progress
    }

    private func item(_ id: String) throws -> ClipboardItem? {
        try context.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.syncID == id })).first
    }

    private func save() throws { try context.save() }
}
