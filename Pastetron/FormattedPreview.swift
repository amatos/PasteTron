import AppKit

/// The start of a rich text item, styled for the history list. Only bold, italics, underline and
/// strikethrough are kept, so that unusual fonts, sizes and colors don't make the list hard to read.
enum FormattedPreview {
    static let maximumLength = 300
    /// Larger items would make the list slow, so they appear as plain text. HTML is much slower to read.
    static let maximumRTFSize = 256 * 1024
    static let maximumHTMLSize = 64 * 1024

    static func make(rtf: Data?, html: Data?) -> AttributedString? {
        guard let source = attributedString(rtf: rtf, html: html) else { return nil }
        let text = source.string as NSString
        let visible = CharacterSet.whitespacesAndNewlines.inverted
        let start = text.rangeOfCharacter(from: visible).location
        guard start != NSNotFound else { return nil }
        let limit = NSRange(location: start, length: min(maximumLength, text.length - start))
        let range = text.rangeOfComposedCharacterSequences(for: limit)

        var preview = AttributedString()
        source.enumerateAttributes(in: range) { attributes, range, _ in
            let string = text.substring(with: range).replacing("\u{FFFC}", with: "")  // Attachments
            var run = AttributedString(string)
            var intent = InlinePresentationIntent()
            let traits = (attributes[.font] as? NSFont)?.fontDescriptor.symbolicTraits ?? []
            if traits.contains(.bold) { intent.insert(.stronglyEmphasized) }
            if traits.contains(.italic) { intent.insert(.emphasized) }
            if isSet(attributes[.strikethroughStyle]) { intent.insert(.strikethrough) }
            if !intent.isEmpty { run.inlinePresentationIntent = intent }
            if isSet(attributes[.underlineStyle]) { run.underlineStyle = .single }
            preview.append(run)
        }
        while preview.characters.last?.isWhitespace == true {
            preview.characters.removeLast()
        }
        return preview.characters.isEmpty ? nil : preview
    }

    private static func attributedString(rtf: Data?, html: Data?) -> NSAttributedString? {
        if let rtf, rtf.count <= maximumRTFSize {
            return NSAttributedString(rtf: rtf, documentAttributes: nil)
        }
        if let html, html.count <= maximumHTMLSize {
            return NSAttributedString(
                html: html, options: [.characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil)
        }
        return nil
    }

    private static func isSet(_ style: Any?) -> Bool {
        (style as? Int ?? 0) != 0
    }
}
