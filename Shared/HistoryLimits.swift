import Foundation

/// How much history is kept.
struct HistoryLimits: Equatable {
    var days: Int
    /// The total size in bytes.
    var size: Int

    /// The items that are too old, and the oldest ones that don't fit in the total size.
    func itemsOutside(_ newestFirst: [ClipboardItem], now: Date) -> [ClipboardItem] {
        let cutoff = now.addingTimeInterval(-Double(days) * 24 * 60 * 60)
        var totalSize = 0
        let firstOutside = newestFirst.firstIndex { item in
            totalSize += item.size
            return item.copiedAt < cutoff || totalSize > size
        }
        return firstOutside.map { Array(newestFirst[$0...]) } ?? []
    }
}
