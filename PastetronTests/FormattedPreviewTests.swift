import AppKit
import Testing

@testable import Pastetron

@MainActor
struct FormattedPreviewTests {
    private static let markup =
        "a <b>bold</b> <i>italic</i> <u>under</u> <s>strike</s> <span style='font-weight:700'>css</span>"

    private func intent(of word: String, in text: AttributedString) throws -> InlinePresentationIntent? {
        text[try #require(text.range(of: word))].inlinePresentationIntent
    }

    private func check(_ preview: AttributedString) throws {
        #expect(String(preview.characters) == "a bold italic under strike css")
        #expect(try intent(of: "a ", in: preview) == nil)
        #expect(try intent(of: "bold", in: preview) == .stronglyEmphasized)
        #expect(try intent(of: "italic", in: preview) == .emphasized)
        #expect(try intent(of: "strike", in: preview) == .strikethrough)
        #expect(try intent(of: "css", in: preview) == .stronglyEmphasized)
        #expect(preview[try #require(preview.range(of: "under"))].underlineStyle == .single)
    }

    @Test func stylesHTML() throws {
        try check(try #require(FormattedPreview.make(rtf: nil, html: Data(Self.markup.utf8))))
    }

    @Test func stylesRTF() throws {
        let source = try #require(NSAttributedString(html: Data(Self.markup.utf8), documentAttributes: nil))
        let rtf = source.rtf(from: NSRange(location: 0, length: source.length))
        try check(try #require(FormattedPreview.make(rtf: rtf, html: nil)))
    }

    @Test func readsHTMLAsUTF8() throws {
        let preview = try #require(FormattedPreview.make(rtf: nil, html: Data("<b>João</b> 🌲".utf8)))
        #expect(String(preview.characters) == "João 🌲")
    }

    @Test func dropsFontsSizesAndColors() throws {
        let html = Data("<h1 style='color:white;font-size:80px'>Title</h1>".utf8)
        let preview = try #require(FormattedPreview.make(rtf: nil, html: html))
        let styled = NSAttributedString(preview)
        let keys = styled.attributes(at: 0, effectiveRange: nil).keys
        #expect(!keys.contains(.font) && !keys.contains(.foregroundColor))
    }

    @Test func shortensLongTextWithoutSplittingCharacters() throws {
        let html = Data(("  " + String(repeating: "🇵🇹", count: 400)).utf8)
        let preview = try #require(FormattedPreview.make(rtf: nil, html: html))
        #expect(preview.characters.allSatisfy { $0 == "🇵🇹" })
        #expect(preview.characters.count < 100)
    }

    @Test func leavesPlainEmptyAndHugeItemsToPlainText() {
        #expect(FormattedPreview.make(rtf: nil, html: nil) == nil)
        #expect(FormattedPreview.make(rtf: nil, html: Data(" \n ".utf8)) == nil)
        let huge = Data(repeating: UInt8(ascii: "a"), count: FormattedPreview.maximumHTMLSize + 1)
        #expect(FormattedPreview.make(rtf: nil, html: huge) == nil)
    }
}
