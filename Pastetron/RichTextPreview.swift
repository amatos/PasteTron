import AppKit

extension FormattedPreview {
    static func make(rtf: Data?, html: Data?) -> AttributedString? {
        attributedString(rtf: rtf, html: html).flatMap { make(from: $0, fontIntent: intent) }
    }

    private static func intent(of font: Any) -> InlinePresentationIntent {
        let traits = (font as? NSFont)?.fontDescriptor.symbolicTraits ?? []
        var intent = InlinePresentationIntent()
        if traits.contains(.bold) { intent.insert(.stronglyEmphasized) }
        if traits.contains(.italic) { intent.insert(.emphasized) }
        return intent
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
}
