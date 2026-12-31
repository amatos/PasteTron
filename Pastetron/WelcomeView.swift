import KeyboardShortcuts
import SwiftUI

/// The first-run explanation, shown before macOS asks for clipboard permission.
struct WelcomeView: View {
    let monitor: ClipboardMonitor
    let settings: AppSettings
    let onFinish: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome to PasteTron").font(.title.bold())
            Text(
                "PasteTron needs to read your clipboard to keep a history of what you copy. macOS may ask you to allow this."
            )
            Text(
                "Your history stays on this Mac and is deleted after 24 hours. Copies that apps mark as sensitive are never recorded, and you can choose apps to ignore in Settings."
            )

            if settings.placement.showsMenuBarIcon {
                Text(
                    "To see your history, click \(Image(systemName: "clipboard")) in the menu bar, or open PasteTron again."
                )
            } else {
                Text("To see your history, click PasteTron in the Dock.")
            }
            if let shortcut = KeyboardShortcuts.getShortcut(for: .showHistory) {
                Text("You can also press \(shortcut.description) in any app.")
            }
            Text("In Settings, you can choose to show PasteTron in the menu bar, the Dock or both.")

            if monitor.access == .setupNeeded {
                Button("Continue") {
                    monitor.completeSetup()
                    if monitor.access == .allowed {
                        dismiss()
                        onFinish()
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
            } else if monitor.access == .allowed {
                Label("Clipboard access is allowed.", systemImage: "checkmark.circle")
            } else {
                ClipboardAccessNotice(access: monitor.access)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 440)
        .onAppear { NSApp.activate() }
    }
}
