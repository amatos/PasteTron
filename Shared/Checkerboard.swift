import SwiftUI

/// Makes the transparent areas of an image visible.
struct Checkerboard: View {
    @Environment(\.colorScheme) private var colorScheme

    private static let squareSize: CGFloat = 6

    var body: some View {
        Canvas { context, size in
            context.fill(
                Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: colorScheme == .dark ? 0.3 : 1)))
            var squares = Path()
            for row in 0..<Int((size.height / Self.squareSize).rounded(.up)) {
                for column in stride(from: row % 2, to: Int((size.width / Self.squareSize).rounded(.up)), by: 2) {
                    squares.addRect(
                        CGRect(
                            x: CGFloat(column) * Self.squareSize, y: CGFloat(row) * Self.squareSize,
                            width: Self.squareSize, height: Self.squareSize))
                }
            }
            context.fill(squares, with: .color(Color(white: colorScheme == .dark ? 0.2 : 0.85)))
        }
    }
}
