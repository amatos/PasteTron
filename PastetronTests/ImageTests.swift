import AppKit
import Testing
import UniformTypeIdentifiers

@testable import Pastetron

@MainActor
struct ImageTests {
    private let environment: TestEnvironment

    init() throws { environment = try TestEnvironment() }

    private func image(_ type: UTType, width: Int = 40, height: Int = 20) throws -> Data {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(NSColor.systemRed.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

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
}
