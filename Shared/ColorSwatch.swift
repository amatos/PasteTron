import SwiftUI

/// Shows the color of an item next to its text.
struct ColorSwatch: View {
    let code: ColorCode

    /// Grows with the text.
    @ScaledMetric private var size: CGFloat = 16

    var body: some View {
        code.color.color.opacity(code.opacity)
            .background(Checkerboard())
            .clipShape(.rect(cornerRadius: 4))
            // Keeps colors like the background visible.
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.secondary.opacity(0.5)) }
            .frame(width: size, height: size)
            // The text next to it says the same.
            .accessibilityHidden(true)
    }
}
