import Foundation
import SwiftData
import os

/// How much history is kept.
struct HistoryLimits: Equatable {
    var days: Int
    /// The total size in bytes.
    var size: Int
}

/// Adds and removes history entries, and keeps history within its limits.
final class HistoryStore {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    /// Runs after history was changed on this Mac.
    var onChange: () -> Void = {}
    /// Set while history syncs. Checks that the limits are the ones all Macs share.
    var confirmLimits: (() async -> Bool)?
    private var isConfirmingLimits = false
    private let settings: AppSettings
    private let logger = Logger(subsystem: "Pastetron", category: "history")

    init(container: ModelContainer, settings: AppSettings) {
        self.container = container
        self.settings = settings
        completeOldItems()
    }

    /// Adds an entry. If history already has identical content, that entry moves to the top instead.
    func add(_ content: CapturedContent, from sourceApp: String? = nil, at date: Date = .now) {
        if let item = merge(duplicates(of: content)) {
            item.copiedAt = date
            item.sourceApp = sourceApp
            item.needsUpload = true
        } else {
            context.insert(ClipboardItem(content: content, sourceApp: sourceApp, copiedAt: date))
        }
        save()
        enforceLimits()
    }

    func remove(_ item: ClipboardItem) {
        delete(item, at: max(.now, item.copiedAt))
        save()
    }

    /// Deletes everything from this Mac only.
    func removeAll() {
        fetch(FetchDescriptor<ClipboardItem>()).forEach(context.delete)
        save()
    }

    /// Removes everything outside the limits the user chose. While history syncs, this happens once
    /// iCloud has confirmed the limits, and not at all without a connection.
    func enforceLimits(now: Date = .now) {
        let outside = items(outside: settings.historyLimits, now: now)
        guard !outside.isEmpty else { return }
        guard let confirmLimits else {
            delete(outside)
            return
        }
        guard !isConfirmingLimits else { return }
        isConfirmingLimits = true
        let ids = Set(outside.map(\.persistentModelID))
        Task {
            defer { isConfirmingLimits = false }
            guard await confirmLimits() else { return }
            // Duplicates count twice toward the total size.
            mergeDuplicates()
            // Items that arrived in the meantime may come with newer limits, so they wait for next time.
            delete(items(outside: settings.historyLimits, now: now).filter { ids.contains($0.persistentModelID) })
        }
    }

    /// Two Macs can record the same content before they hear from each other.
    func mergeDuplicates() {
        var descriptor = FetchDescriptor<ClipboardItem>()
        // Images are only read if another item has the same size.
        descriptor.propertiesToFetch = [\.size, \.text]
        let sameSizeAndText = Dictionary(grouping: fetch(descriptor)) { "\($0.size) \($0.text)" }
        var hasMerged = false
        for var candidates in sameSizeAndText.values {
            while candidates.count > 1 {
                let content = candidates[0].content
                let duplicates = candidates.filter { $0.content == content }
                candidates.removeAll(where: duplicates.contains)
                if duplicates.count > 1 {
                    merge(duplicates)
                    hasMerged = true
                }
            }
        }
        if hasMerged { save() }
    }

    /// Keeps one of several identical items, with the latest date. All Macs must choose the same one,
    /// even if one of them has just copied it again. Otherwise each could delete the other's choice.
    @discardableResult
    private func merge(_ duplicates: [ClipboardItem]) -> ClipboardItem? {
        guard let kept = duplicates.min(by: { ($0.syncID ?? "") < ($1.syncID ?? "") }),
            let latest = duplicates.max(by: { $0.copiedAt < $1.copiedAt })
        else { return nil }
        if latest != kept {
            kept.copiedAt = latest.copiedAt
            kept.sourceApp = latest.sourceApp
            kept.needsUpload = true
        }
        duplicates.filter { $0 != kept }.forEach { delete($0, at: $0.copiedAt) }
        return kept
    }

    private func delete(_ items: [ClipboardItem]) {
        guard !items.isEmpty else { return }
        items.forEach { delete($0, at: $0.copiedAt) }
        save()
    }

    /// Other Macs delete the item too, unless it was copied again after `date`. When Pastetron cleans up
    /// by itself, that is the date of the copy it knows, so that any newer copy survives.
    private func delete(_ item: ClipboardItem, at date: Date) {
        if settings.isSyncOn, let id = item.syncID {
            context.insert(ItemDeletion(syncID: id, date: date, cloudRecord: item.cloudRecord))
        }
        context.delete(item)
    }

    /// The items that are too old, and the oldest ones that don't fit in the total size.
    func items(outside limits: HistoryLimits, now: Date = .now) -> [ClipboardItem] {
        var newestFirst = FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.copiedAt, order: .reverse)])
        // Without this, every check would read all the images in history.
        newestFirst.propertiesToFetch = [\.copiedAt, \.size]
        let items = fetch(newestFirst)

        let cutoff = now.addingTimeInterval(-Double(limits.days) * 24 * 60 * 60)
        var totalSize = 0
        let firstOutside = items.firstIndex { item in
            totalSize += item.size
            return item.copiedAt < cutoff || totalSize > limits.size
        }
        return firstOutside.map { Array(items[$0...]) } ?? []
    }

    private func duplicates(of content: CapturedContent) -> [ClipboardItem] {
        let text = content.text
        let size = content.size
        // Images have no text to compare, so the size avoids reading every image in history.
        let candidates = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.size == size && $0.text == text }
        )
        return fetch(candidates).filter { $0.content == content }
    }

    /// Items recorded before v0.3.0 have no stored size, and before v0.6.0 no sync ID.
    private func completeOldItems() {
        let items = fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.size == 0 || $0.syncID == nil }))
        guard !items.isEmpty else { return }
        for item in items {
            if item.size == 0 { item.size = item.content.size }
            if item.syncID == nil { item.syncID = UUID().uuidString }
        }
        save()
    }

    private func fetch(_ descriptor: FetchDescriptor<ClipboardItem>) -> [ClipboardItem] {
        do {
            return try context.fetch(descriptor)
        } catch {
            logger.error("Could not read history: \(error)")
            return []
        }
    }

    private func save() {
        do {
            try context.save()
        } catch {
            logger.error("Could not save history: \(error)")
        }
        onChange()
    }
}
