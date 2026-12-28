import Foundation
import SwiftData
import os

/// Adds, removes and expires history entries.
final class HistoryStore {
    static let maximumAge: TimeInterval = 24 * 60 * 60

    private let context: ModelContext
    private let logger = Logger(subsystem: "Pastetron", category: "history")

    init(context: ModelContext) {
        self.context = context
    }

    func add(_ content: CapturedContent, at date: Date = .now) {
        context.insert(ClipboardItem(content: content, copiedAt: date))
        save()
    }

    func remove(_ item: ClipboardItem) {
        context.delete(item)
        save()
    }

    func removeExpired(now: Date = .now) {
        let cutoff = now.addingTimeInterval(-Self.maximumAge)
        let expired = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.copiedAt < cutoff })
        do {
            let items = try context.fetch(expired)
            guard !items.isEmpty else { return }
            items.forEach(context.delete)
            save()
        } catch {
            logger.error("Could not find expired items: \(error)")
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
