import SwiftUI

struct MenuContent: View {
    var body: some View {
        Text("No Clipboard Items")

        Divider()

        Button("Quit Pastetron") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
