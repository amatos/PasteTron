import SwiftUI

struct MenuContent: View {
    let model: AppModel

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if model.monitor.access != .allowed {
            Button("Clipboard Access Needed…") {
                openWindow(id: WindowID.welcome)
                NSApp.activate()
            }
            Divider()
        }

        Button("Show History") {
            model.showHistory()
        }

        Button("Settings…") {
            openSettings()
            NSApp.activate()
        }
        .keyboardShortcut(",")

        Divider()

        Button("Quit Pastetron") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
