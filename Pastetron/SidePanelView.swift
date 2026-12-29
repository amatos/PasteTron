import SwiftUI

/// The side panel's shape, with a header and footer that stay in place around the scrolling history.
struct SidePanelView<Content: View>: View {
    let edge: PanelEdge
    let onShowAbout: () -> Void
    let onShowSettings: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Button("Pastetron", action: onShowAbout)
                .buttonStyle(.plain)
                .font(.headline)
                .pointerStyle(.link)
                .help("About Pastetron")
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 12)
            content
                .frame(maxHeight: .infinity)
            Divider()
            HStack {
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text("Version \(version)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Settings", systemImage: "gearshape", action: onShowSettings)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Settings")
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
        }
        .background(.regularMaterial)
        .clipShape(edge.panelShape)
    }
}

extension PanelEdge {
    /// Only the corners facing away from the screen edge are rounded.
    var panelShape: UnevenRoundedRectangle {
        let radius: CGFloat = 16
        return switch self {
        case .left: UnevenRoundedRectangle(bottomTrailingRadius: radius, topTrailingRadius: radius)
        case .right: UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: radius)
        }
    }
}
