import SwiftUI

/// Explains why nothing is being recorded and how to allow it.
struct ClipboardAccessNotice: View {
    let access: ClipboardMonitor.Access

    @Environment(\.openURL) private var openURL
    @Environment(\.openWindow) private var openWindow

    private static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard"
    )!

    var body: some View {
        switch access {
        case .allowed:
            EmptyView()
        case .setupNeeded:
            notice("PasteTron isn't recording yet. Finish setup to start your history.") {
                Button("Finish Setup…") {
                    openWindow(id: WindowID.welcome)
                    NSApp.activate()
                }
            }
        case .asksEveryTime:
            notice(
                "Nothing is being recorded, because macOS would ask you about every copy. In System Settings, set PasteTron to Allow."
            ) { settingsButton }
        case .denied:
            notice(
                "Nothing is being recorded, because clipboard access is denied. In System Settings, set PasteTron to Allow."
            ) { settingsButton }
        }
    }

    private var settingsButton: some View {
        Button("Open System Settings") { openURL(Self.settingsURL) }
    }

    private func notice(_ text: LocalizedStringKey, @ViewBuilder action: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(text, systemImage: "exclamationmark.triangle")
            action()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .layoutPriority(1)
    }
}
