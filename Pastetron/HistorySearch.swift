import Foundation

/// Finds history items by their text, link, source app or content type, ignoring case and accents.
struct HistorySearch {
    private let query: String

    init(_ text: String) {
        query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// All items match an empty search.
    func matches(in items: [ClipboardItem]) -> [ClipboardItem] {
        guard !query.isEmpty else { return items }
        // Looking up an app is slow if it is not installed, so each one is looked up only once.
        let apps = Set(items.compactMap(\.sourceApp)).filter { SourceApp.find($0).map { contains($0.name) } ?? false }
        return items.filter { item in
            item.sourceApp.map(apps.contains) ?? false
                || isTypeName(item.typeName)
                || contains(item.text)
                || item.urlString.map(contains) ?? false
        }
    }

    private func contains(_ text: String) -> Bool {
        text.localizedStandardContains(query)
    }

    /// Only the full name counts. Otherwise the first letters of any word starting with "te" would
    /// match every text item.
    private func isTypeName(_ name: String) -> Bool {
        name.compare(query, options: [.caseInsensitive, .diacriticInsensitive], locale: .current) == .orderedSame
    }
}
