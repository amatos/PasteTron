import SwiftUI

/// An sRGB color with components from 0 to 1.
nonisolated struct RGBColor: Equatable {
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

/// How a color is stored in iCloud, as `0xRRGGBB`.
nonisolated extension RGBColor {
    init(hex: Int) {
        func component(_ shift: Int) -> Double { Double((hex >> shift) & 0xFF) / 255 }
        self.init(red: component(16), green: component(8), blue: component(0))
    }

    var hex: Int {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return byte(red) << 16 | byte(green) << 8 | byte(blue)
    }
}
