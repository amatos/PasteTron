import AppKit
import Testing

@testable import Pastetron

@MainActor
struct CapturedContentTests {
    private let environment: TestEnvironment

    init() throws { environment = try TestEnvironment() }

    private func capture(_ values: [NSPasteboard.PasteboardType: String]) -> CapturedContent? {
        environment.copy(values)
        return CapturedContent(pasteboard: environment.pasteboard)
    }

    @Test func readsPlainText() {
        #expect(capture([.string: "hello"]) == CapturedContent(text: "hello"))
    }

    @Test func keepsRichTextFormats() {
        let content = capture([.string: "hi", .rtf: "{\\rtf1 hi}", .html: "<b>hi</b>"])
        #expect(content?.rtf == Data("{\\rtf1 hi}".utf8))
        #expect(content?.html == Data("<b>hi</b>".utf8))
    }

    @Test func convertsRTFDWhenThereIsNoRTF() throws {
        let bold = NSAttributedString(string: "hi", attributes: [.font: NSFont.boldSystemFont(ofSize: 13)])
        let rtfd = try #require(bold.rtfd(from: NSRange(location: 0, length: 2), documentAttributes: [:]))
        let item = NSPasteboardItem()
        item.setString("hi", forType: .string)
        item.setData(rtfd, forType: .rtfd)
        environment.pasteboard.clearContents()
        environment.pasteboard.writeObjects([item])

        let rtf = try #require(CapturedContent(pasteboard: environment.pasteboard)?.rtf)
        let text = try #require(NSAttributedString(rtf: rtf, documentAttributes: nil))
        let font = try #require(text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        #expect(text.string == "hi")
        #expect(font.fontDescriptor.symbolicTraits.contains(.bold))
    }

    @Test(arguments: ["https://example.com/a?b=c", " http://example.com\n"])
    func recognizesTextThatIsALink(text: String) {
        #expect(capture([.string: text])?.urlString == text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @Test(arguments: ["see https://example.com", "example.com", "https:", "mailto:a@example.com"])
    func leavesOtherTextAlone(text: String) throws {
        let content = try #require(capture([.string: text]))
        #expect(content.urlString == nil)
    }

    @Test func readsLinkWithoutText() {
        let content = capture([.URL: "https://example.com"])
        #expect(content == CapturedContent(text: "https://example.com", urlString: "https://example.com"))
    }

    @Test(arguments: [NSPasteboard.PasteboardType.concealed, .transient, .fileURL])
    func skipsMarkedCopiesAndFiles(type: NSPasteboard.PasteboardType) {
        #expect(capture([.string: "secret", type: "file:///tmp/a"]) == nil)
    }

    @Test func skipsMarkerOnALaterItem() {
        let first = NSPasteboardItem()
        first.setString("a", forType: .string)
        let second = NSPasteboardItem()
        second.setString("b", forType: .concealed)
        environment.pasteboard.clearContents()
        environment.pasteboard.writeObjects([first, second])
        #expect(CapturedContent(pasteboard: environment.pasteboard) == nil)
    }

    @Test func skipsEmptyAndNonTextContent() {
        #expect(capture([.string: ""]) == nil)
        #expect(capture([.png: "not text"]) == nil)
    }

    @Test func writingAndReadingKeepsEverything() {
        let content = CapturedContent(
            text: "hi", urlString: "https://example.com", rtf: Data("{\\rtf1 hi}".utf8), html: Data("<b>hi</b>".utf8))
        content.write(to: environment.pasteboard)
        #expect(CapturedContent(pasteboard: environment.pasteboard) == content)
    }
}
