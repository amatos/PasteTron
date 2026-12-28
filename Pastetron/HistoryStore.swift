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
    private let context: ModelContext
    private let settings: AppSettings
    private let logger = Logger(subsystem: "Pastetron", category: "history")

    init(context: ModelContext, settings: AppSettings) {
        self.context = context
        self.settings = settings
        addMissingSizes()
    }

    /// Adds an entry. If history already has identical content, that entry moves to the top instead.
    func add(_ content: CapturedContent, from sourceApp: String? = nil, at date: Date = .now) {
        let duplicates = duplicates(of: content)
        if let item = duplicates.first {
            item.copiedAt = date
            item.sourceApp = sourceApp
            // Versions before v0.3.0 could record the same content more than once.
            duplicates.dropFirst().forEach(context.delete)
        } else {
            context.insert(ClipboardItem(content: content, sourceApp: sourceApp, copiedAt: date))
        }
        save()
        enforceLimits()
    }

    func remove(_ item: ClipboardItem) {
        context.delete(item)
        save()
    }

    /// Removes everything outside the limits the user chose.
    func enforceLimits(now: Date = .now) {
        let items = items(outside: settings.historyLimits, now: now)
        guard !items.isEmpty else { return }
        items.forEach(context.delete)
        save()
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
            predicate: #Predicate { $0.size == size && $0.text == text },
            sortBy: [SortDescriptor(\.copiedAt, order: .reverse)]
        )
        return fetch(candidates).filter { $0.content == content }
    }

    /// Items recorded before v0.3.0 have no stored size.
    private func addMissingSizes() {
        let items = fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.size == 0 }))
        guard !items.isEmpty else { return }
        for item in items { item.size = item.content.size }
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
    }
}
