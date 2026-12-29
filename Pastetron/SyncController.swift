import Foundation
import Observation
import os

/// Turns iCloud sync on and off, and keeps this Mac in agreement with the user's other Macs.
@Observable
final class SyncController {
    /// Why sync is not working, or why it was turned off.
    private(set) var message: String?
    /// True while a change that the user asked for is under way.
    private(set) var isBusy = false

    var isAvailable: Bool { cloud != nil }
    /// Whether the user turned sync on. It may still be waiting for iCloud.
    var isOn: Bool { isAvailable && settings.isSyncOn }
    var isConnected: Bool { database.isSyncing }

    /// Reopening the database invalidates the items on screen, so history must not be open.
    @ObservationIgnored var isHistoryOpen: () -> Bool = { false }
    @ObservationIgnored var closeHistory: () -> Void = {}

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let store: HistoryStore
    @ObservationIgnored private let database: HistoryDatabase
    @ObservationIgnored private let cloud: (any CloudStore)?
    /// Counts the changes made on this Mac, to notice when an answer from iCloud is out of date.
    @ObservationIgnored private var changeCount = 0
    /// How far this Mac knows the changes to the history in iCloud.
    @ObservationIgnored private var historyToken: Data?
    @ObservationIgnored private var lastRefresh: ContinuousClock.Instant?
    /// True if iCloud has changes that could not be fetched yet.
    @ObservationIgnored private var isFetchPending = false
    private var canReconnect: Bool { !isHistoryOpen() && !database.isTransferring }
    @ObservationIgnored private let deletionCheckInterval: Duration
    @ObservationIgnored private var deletionTask: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "Pastetron", category: "sync")

    init(
        settings: AppSettings, store: HistoryStore, database: HistoryDatabase, cloud: (any CloudStore)?,
        deletionCheckInterval: Duration = .seconds(15)
    ) {
        self.settings = settings
        self.store = store
        self.database = database
        self.cloud = cloud
        self.deletionCheckInterval = deletionCheckInterval
        updateStore()
        database.onReopen = { [store] in store.context = $0 }
        database.onSyncEvent = { [weak self] in self?.handle($0) }
        if settings.isCloudDeletionPending { finishDeletion() }
    }

    /// The limits that the user's other Macs share, or nil if there are none.
    func cloudLimits() async throws -> HistoryLimits? {
        guard let cloud else { throw CloudError.noAccount }
        try await cloud.checkAccount()
        return try await cloud.loadState()?.limits
    }

    /// Merges this Mac's history with the one in iCloud. The limits then apply to all synced Macs.
    func turnOn(limits: HistoryLimits) async throws {
        guard let cloud, !settings.isSyncOn else { return }
        try await change {
            try await cloud.checkAccount()
            let state = CloudState(historyID: try await cloud.loadState()?.historyID ?? UUID(), limits: limits)
            let token = try await cloud.historyChanges(since: nil).token
            // The limits come first. Otherwise other Macs could delete what this one uploads.
            try await cloud.saveState(state)
            closeHistory()
            try database.startOver()
            settings.historyLimits = limits
            settings.syncedHistoryID = state.historyID
            settings.isCloudDeletionPending = false
            settings.isSyncOn = true
            updateStore()
            historyToken = token
            try database.setSyncing(true)
        }
    }

    /// This Mac keeps its history. What is in iCloud stays there for the other Macs.
    func turnOff() throws {
        message = nil
        try stop()
    }

    /// Deletes history from iCloud and turns sync off on all Macs, which keep their local history.
    func deleteFromCloud() async throws {
        guard let cloud else { return }
        try await change {
            // Other Macs stop syncing when they see the new ID, so it must be there first.
            try await cloud.saveState(CloudState(historyID: UUID(), limits: nil))
            try stop()
            defer { finishDeletion() }
            try await cloud.deleteHistory()
        }
    }

    /// Deletes history from iCloud until it stays away. An upload that was already under way when sync
    /// stopped can bring it back.
    private func finishDeletion() {
        guard let cloud else { return }
        settings.isCloudDeletionPending = true
        deletionTask?.cancel()
        deletionTask = Task { [weak self, settings, deletionCheckInterval, logger] in
            while !Task.isCancelled {
                do {
                    if try await cloud.hasHistory() { try await self?.deleteUnwantedHistory(from: cloud) }
                    try await Task.sleep(for: deletionCheckInterval)
                    guard settings.isCloudDeletionPending else { return }
                    if try await !cloud.hasHistory() {
                        settings.isCloudDeletionPending = false
                        return
                    }
                } catch {
                    logger.error("Could not finish deleting history from iCloud: \(error)")
                    try? await Task.sleep(for: deletionCheckInterval)
                }
            }
        }
    }

    /// If a Mac has turned sync on since the deletion, the history in iCloud is wanted.
    private func deleteUnwantedHistory(from cloud: any CloudStore) async throws {
        guard try await cloud.loadState()?.limits == nil, !settings.isSyncOn else {
            settings.isCloudDeletionPending = false
            return
        }
        try await cloud.deleteHistory()
    }

    /// Changes the limits on all synced Macs.
    func changeLimits(to limits: HistoryLimits) async throws {
        if isOn, let cloud, let id = settings.syncedHistoryID {
            try await change {
                guard try await cloud.loadState()?.historyID == id else {
                    // Sync was turned off by another Mac, so this only concerns the local history.
                    try stop()
                    return
                }
                try await cloud.saveState(CloudState(historyID: id, limits: limits))
            }
        }
        settings.historyLimits = limits
    }

    /// Meant to be called every few seconds. Asks iCloud every five minutes, or right away if the last
    /// attempt failed, history is not syncing yet, or changes that had to wait can now be fetched.
    func refreshIfDue(now: ContinuousClock.Instant = .now) async {
        guard isOn else { return }
        if isConnected, message == nil, !(isFetchPending && canReconnect),
            let lastRefresh, now - lastRefresh < .seconds(300)
        {
            return
        }
        lastRefresh = now
        if await refresh() { await fetchMissedChanges() }
    }

    /// macOS normally announces changes from other Macs, but not every announcement arrives.
    private func fetchMissedChanges() async {
        guard isConnected, let cloud, !isBusy else { return }
        let changeCount = changeCount
        do {
            let changes = try await cloud.historyChanges(since: historyToken)
            guard isConnected, !isBusy, changeCount == self.changeCount else { return }
            isFetchPending = changes.isChanged && !canReconnect
            if isFetchPending {
                // The token stays the same, so the next check finds these changes again.
                let reason = isHistoryOpen() ? "history is open" : "a transfer is under way"
                logger.notice("Changes in iCloud have to wait, because \(reason, privacy: .public)")
                return
            }
            if changes.isChanged {
                // SwiftData fetches changes when it connects. The next call of `refreshIfDue` does that,
                // because connecting fails until the old connection is completely gone.
                logger.notice("Disconnecting, to fetch changes from iCloud with a new connection")
                try database.setSyncing(false)
            }
            historyToken = changes.token
        } catch {
            report(error)
        }
    }

    /// Adopts what other Macs changed, and connects if that has not happened yet. Returns whether the
    /// limits on this Mac are up to date.
    @discardableResult
    func refresh() async -> Bool {
        guard isOn, let cloud, !isBusy else { return false }
        let changeCount = changeCount
        do {
            let state = try await cloud.loadState()
            // Connecting fetches everything up to at least this point.
            let token = isConnected ? nil : try await cloud.historyChanges(since: nil).token
            guard isOn, !isBusy, changeCount == self.changeCount else { return false }
            guard let state, state.historyID == settings.syncedHistoryID, let limits = state.limits else {
                try stop()
                message = String(
                    localized: "Sync was turned off because history was deleted from iCloud. This Mac kept its history.")
                // This Mac may have uploaded its history again before it noticed.
                if state?.limits == nil { finishDeletion() }
                return false
            }
            if settings.historyLimits != limits { settings.historyLimits = limits }
            if !database.isSyncing, !isHistoryOpen(), let token {
                historyToken = token
                logger.notice("Connecting to iCloud")
                try database.setSyncing(true)
            }
            message = nil
            return true
        } catch {
            report(error)
            return false
        }
    }

    private func handle(_ event: HistoryDatabase.SyncEvent) {
        switch event {
        case .imported:
            store.mergeDuplicates()
            store.enforceLimits()
        case .finished:
            break
        case .failed(let error):
            report(error)
            // One reason to fail is that another Mac deleted history from iCloud.
            Task { await refresh() }
        }
    }

    private func change(_ work: () async throws -> Void) async throws {
        guard !isBusy else { throw CancellationError() }
        isBusy = true
        changeCount += 1
        defer { isBusy = false }
        message = nil
        try await work()
    }

    private func stop() throws {
        changeCount += 1
        settings.isSyncOn = false
        settings.syncedHistoryID = nil
        updateStore()
        guard database.isSyncing else { return }
        closeHistory()
        try database.setSyncing(false)
    }

    /// With sync on, deleting items deletes them on all Macs. This Mac may have old limits, so it must
    /// ask iCloud for the current ones first.
    private func updateStore() {
        store.confirmLimits = isOn ? { [weak self] in await self?.refresh() ?? false } : nil
    }

    private func report(_ error: any Error) {
        logger.error("Sync failed: \(error)")
        message =
            if case CloudError.noConnection = CloudError.readable(error) {
                String(localized: "Can't reach iCloud. Pastetron will try again automatically.")
            } else {
                error.localizedDescription
            }
    }
}
