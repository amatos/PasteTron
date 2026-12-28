import AppKit
import SwiftUI

/// How the app a copy came from appears in the history list.
struct SourceApp {
    let name: String
    let icon: NSImage
    let color: RGBColor

    /// Finding an icon's color takes a moment, and the same few apps fill most of the list.
    private static var cache: [String: SourceApp] = [:]

    /// Returns nil if the app is not installed on this Mac.
    static func find(_ bundleID: String) -> SourceApp? {
        if let app = cache[bundleID] { return app }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        let image = icon.cgImage(forProposedRect: nil, context: nil, hints: nil)
        let app = SourceApp(
            name: url.deletingPathExtension().lastPathComponent,
            icon: icon,
            color: image.flatMap(RGBColor.init(primaryColorOf:)) ?? .neutral
        )
        cache[bundleID] = app
        return app
    }
}

/// An sRGB color with components from 0 to 1.
struct RGBColor: Equatable {
    static let neutral = RGBColor(red: 0.45, green: 0.45, blue: 0.45)

    var red: Double
    var green: Double
    var blue: Double

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    /// Black or white, whichever has the higher WCAG contrast on this color.
    var textColor: Color { prefersDarkText ? .black : .white }

    var prefersDarkText: Bool {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        return (luminance + 0.05) / 0.05 > 1.05 / (luminance + 0.05)
    }
}

extension RGBColor {
    /// The most common vivid color of an image, or its average color if it is mostly gray.
    init?(primaryColorOf image: CGImage) {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return nil }

        var all = ColorSum()
        var hues = [ColorSum](repeating: ColorSum(), count: 12)
        for start in stride(from: 0, to: pixels.count, by: 4) {
            // Mostly transparent pixels are shadows and rounded edges.
            let alpha = Double(pixels[start + 3])
            guard alpha > 127 else { continue }
            let color = RGBColor(
                red: min(Double(pixels[start]) / alpha, 1),
                green: min(Double(pixels[start + 1]) / alpha, 1),
                blue: min(Double(pixels[start + 2]) / alpha, 1)
            )
            all.add(color)
            let vividness = max(color.red, color.green, color.blue) - min(color.red, color.green, color.blue)
            if vividness > 0.25 { hues[Int(color.hue * 12) % 12].add(color) }
        }
        guard all.count > 0 else { return nil }
        let vivid = hues.max { $0.count < $1.count }!
        self = vivid.count >= all.count * 0.1 ? vivid.average : all.average
    }

    /// From 0 to 1. Only meaningful for colors that are not gray.
    private var hue: Double {
        Double(NSColor(srgbRed: red, green: green, blue: blue, alpha: 1).hueComponent)
    }

    private struct ColorSum {
        var count = 0.0
        var red = 0.0
        var green = 0.0
        var blue = 0.0

        mutating func add(_ color: RGBColor) {
            count += 1
            red += color.red
            green += color.green
            blue += color.blue
        }

        var average: RGBColor { RGBColor(red: red / count, green: green / count, blue: blue / count) }
    }
}
