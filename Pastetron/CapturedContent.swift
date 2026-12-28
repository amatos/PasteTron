import AppKit

/// Text-based clipboard content, read from or written to a pasteboard.
struct CapturedContent: Equatable {
    var text: String
    var urlString: String?
    var rtf: Data?
    var html: Data?
}

extension CapturedContent {
    /// Markers from nspasteboard.org that apps such as password managers put on sensitive copies.
    private static let skippedTypes: Set<NSPasteboard.PasteboardType> = [
        .init("org.nspasteboard.ConcealedType"),
        .init("org.nspasteboard.TransientType"),
    ]

    /// Returns nil if the pasteboard holds nothing that should be recorded.
    init?(pasteboard: NSPasteboard) {
        let itemTypes = pasteboard.pasteboardItems?.flatMap(\.types) ?? []
        let types = Set(itemTypes + (pasteboard.types ?? []))
        // Copied files also offer their name as text, which is not what the user copied.
        guard types.isDisjoint(with: Self.skippedTypes), !types.contains(.fileURL) else { return nil }

        let url = pasteboard.string(forType: .URL)
        guard let text = pasteboard.string(forType: .string) ?? url, !text.isEmpty else { return nil }

        self.text = text
        urlString = url ?? Self.webLink(in: text)
        rtf = pasteboard.data(forType: .rtf) ?? Self.rtf(fromRTFD: pasteboard.data(forType: .rtfd))
        html = pasteboard.data(forType: .html)
    }

    func write(to pasteboard: NSPasteboard) {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if let urlString { item.setString(urlString, forType: .URL) }
        if let rtf { item.setData(rtf, forType: .rtf) }
        if let html { item.setData(html, forType: .html) }
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }

    /// RTFD is rich text with attachments. This keeps the text and its formatting only.
    private static func rtf(fromRTFD data: Data?) -> Data? {
        guard let data, let text = NSAttributedString(rtfd: data, documentAttributes: nil) else { return nil }
        return text.rtf(from: NSRange(location: 0, length: text.length))
    }

    /// The text as a web link, if the whole text is one.
    private static func webLink(in text: String) -> String? {
        guard text.utf8.count <= 8192 else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace),
            let url = URL(string: trimmed),
            ["http", "https"].contains(url.scheme?.lowercased()),
            url.host() != nil
        else { return nil }
        return trimmed
    }
}
