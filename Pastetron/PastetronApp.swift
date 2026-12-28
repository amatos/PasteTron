import SwiftUI

@main
struct PastetronApp: App {
    var body: some Scene {
        MenuBarExtra("Pastetron", systemImage: "clipboard") {
            MenuContent()
        }
    }
}
