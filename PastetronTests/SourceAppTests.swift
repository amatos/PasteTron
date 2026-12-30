import AppKit
import Testing

@testable import Pastetron

@MainActor
struct SourceAppTests {
    /// Draws colored columns with the given widths, 100 in total.
    private func image(_ columns: [(NSColor, Int)]) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        var x = 0
        for (color, width) in columns {
            context.setFillColor(color.cgColor)
            context.fill(CGRect(x: x, y: 0, width: width, height: 100))
            x += width
        }
        return try #require(context.makeImage())
    }

    private let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    private let blue = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
    private let white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

    @Test func primaryColorIsTheMostCommonVividColor() throws {
        let color = try #require(RGBColor(primaryColorOf: try image([(white, 50), (blue, 30), (red, 20)])))
        #expect(color.blue > 0.9)
        #expect(color.red < 0.2)
    }

    @Test func primaryColorOfAGrayImageIsItsAverage() throws {
        let color = try #require(RGBColor(primaryColorOf: try image([(white, 100)])))
        #expect(color.red > 0.95 && color.green > 0.95 && color.blue > 0.95)
    }

    @Test func transparentImageHasNoPrimaryColor() throws {
        #expect(RGBColor(primaryColorOf: try image([])) == nil)
    }

    @Test func textIsReadableOnTheColor() {
        #expect(RGBColor(red: 1, green: 1, blue: 0).prefersDarkText)
        #expect(!RGBColor(red: 0, green: 0, blue: 0.6).prefersDarkText)
        #expect(!RGBColor.neutral.prefersDarkText)
    }

    @Test func colorsAreStoredAsHexNumbers() {
        #expect(RGBColor(red: 1, green: 0.5, blue: 0).hex == 0xFF8000)
        #expect(RGBColor(hex: 0x336699) == RGBColor(red: 0.2, green: 0.4, blue: 0.6))
        #expect(RGBColor(hex: 0x123456).hex == 0x123456)
    }

    @Test func findsInstalledAppsOnly() {
        #expect(SourceApp.find("com.apple.finder")?.name == "Finder")
        #expect(SourceApp.find("com.example.missing") == nil)
    }
}
