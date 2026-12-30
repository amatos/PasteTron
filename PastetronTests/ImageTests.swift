import AppKit
import Testing
import UniformTypeIdentifiers

@testable import Pastetron

@MainActor
struct ImageTests {
    private let environment: TestEnvironment

    init() throws { environment = try TestEnvironment() }

    private func capture(_ values: [NSPasteboard.PasteboardType: Data]) -> CapturedContent? {
        let item = NSPasteboardItem()
        for (type, value) in values { item.setData(value, forType: type) }
        environment.pasteboard.clearContents()
        environment.pasteboard.writeObjects([item])
        return CapturedContent(pasteboard: environment.pasteboard)
    }

    @Test(arguments: [UTType.png, .jpeg, .gif, .heic])
    func keepsTheOriginalImage(type: UTType) throws {
        let data = try image(type)
        let content = capture([.init(type.identifier): data])
        #expect(content == CapturedContent(image: CapturedImage(data: data, type: type.identifier)))
    }

    @Test func storesTIFFAsPNG() throws {
        let content = try #require(capture([.tiff: try image(.tiff)]))
        #expect(content.image?.type == "public.png")
    }

    @Test func prefersTextOverAPictureOfIt() throws {
        let content = capture([.string: Data("1\t2".utf8), .png: try image(.png)])
        #expect(content == CapturedContent(text: "1\t2"))
    }

    @Test func recordsAnImageCopiedWithItsAddress() throws {
        let address = Data("https://example.com/a.png".utf8)
        let png = try image(.png)
        #expect(capture([.URL: address, .png: png])?.image?.data == png)
        #expect(capture([.URL: address, .string: address, .png: png])?.image?.data == png)
    }

    @Test func skipsConcealedImagesAndFilesWithIcons() throws {
        let png = try image(.png)
        #expect(capture([.concealed: Data(), .png: png]) == nil)
        #expect(capture([.fileURL: Data("file:///a.txt".utf8), .string: Data("a.txt".utf8), .png: png]) == nil)
    }

    @Test func skipsCopiesOverTheSizeLimit() {
        let limit = CapturedContent.maximumSize
        #expect(capture([.string: Data(repeating: UInt8(ascii: "a"), count: limit)]) != nil)
        #expect(capture([.string: Data(repeating: UInt8(ascii: "a"), count: limit + 1)]) == nil)
        #expect(capture([.string: Data("a".utf8), .html: Data(repeating: UInt8(ascii: "a"), count: limit)]) == nil)
    }

    @Test func imageSurvivesHistoryAndCopyingBack() throws {
        let data = try image(.jpeg)
        #expect(capture([.init("public.jpeg"): data]) != nil)
        environment.monitor.check()
        let item = try #require(try environment.items().first)
        environment.pasteboard.clearContents()
        environment.monitor.copy(item)
        #expect(CapturedContent(pasteboard: environment.pasteboard)?.image?.data == data)
        #expect(NSImage(pasteboard: environment.pasteboard) != nil)
        #expect(environment.pasteboard.string(forType: .string) == nil)
    }

    @Test func thumbnailIsSmallAndReportsTheFullSize() async throws {
        let thumbnail = try #require(await Thumbnail.make(from: try image(.png, width: 2000, height: 1000)))
        #expect(thumbnail.width == 2000)
        #expect(thumbnail.height == 1000)
        #expect(thumbnail.image.width == Thumbnail.maximumPixelSize)
        #expect(await Thumbnail.make(from: Data("not an image".utf8)) == nil)
    }

    @Test func previewIsSmallAndKeepsTransparency() async throws {
        let data = try image(.png, width: 2000, height: 1000, pattern: .halfTransparent)
        let thumbnail = try #require(await Thumbnail.make(from: data))
        let preview = try #require(await thumbnail.preview())
        #expect(preview.count <= Thumbnail.maximumPreviewSize)
        let source = try #require(CGImageSourceCreateWithData(preview as CFData, nil))
        #expect(CGImageSourceGetType(source) == "public.heic" as CFString)
        let bitmap = NSBitmapImageRep(cgImage: try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)))
        #expect(bitmap.pixelsWide == 480 && bitmap.pixelsHigh == 240)
        #expect(try #require(bitmap.colorAt(x: 40, y: 120)).alphaComponent > 0.95)
        #expect(try #require(bitmap.colorAt(x: 440, y: 120)).alphaComponent < 0.05)
    }

    @Test func previewOfADetailedImageIsReduced() async throws {
        let data = try image(.png, width: 960, height: 960, pattern: .noise)
        let thumbnail = try #require(await Thumbnail.make(from: data))
        let preview = try #require(await thumbnail.preview())
        #expect(preview.count <= Thumbnail.maximumPreviewSize)
    }

    @Test func smallImagesAreNotEnlarged() async throws {
        let thumbnail = try #require(await Thumbnail.make(from: try image(.png)))
        let preview = try #require(await thumbnail.preview())
        #expect(NSBitmapImageRep(data: preview)?.pixelsWide == 40)
    }

    @Test func dimensionsFollowTheOrientation() async throws {
        let sideways = try image(.jpeg, width: 40, height: 20, orientation: 6)
        let thumbnail = try #require(await Thumbnail.make(from: sideways))
        #expect(thumbnail.width == 20 && thumbnail.height == 40)
    }
}
