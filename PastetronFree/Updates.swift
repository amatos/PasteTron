import Combine
import Sparkle
import SwiftUI

/// Updates with Sparkle, which only the free version contains.
enum Updates {
    static let controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)

    /// For the menu of the menu bar icon. Sparkle turns it off while it is busy.
    static var menuItem: NSMenuItem {
        let item = NSMenuItem(
            title: String(localized: "Check for Updates…"),
            action: #selector(SPUStandardUpdaterController.checkForUpdates), keyEquivalent: "")
        item.target = controller
        return item
    }
}

/// The item in the app menu.
struct CheckForUpdatesButton: View {
    @State private var canCheck = false

    var body: some View {
        Button("Check for Updates…") { Updates.controller.checkForUpdates(nil) }
            .disabled(!canCheck)
            .onReceive(Updates.controller.updater.publisher(for: \.canCheckForUpdates)) { canCheck = $0 }
    }
}

/// Sparkle stores this setting, and also asks for it the second time the app opens.
struct AutomaticUpdateChecksToggle: View {
    private let updater = Updates.controller.updater
    @State private var isOn = false

    var body: some View {
        Toggle(
            "Automatically check for updates",
            isOn: Binding(get: { isOn }, set: { updater.automaticallyChecksForUpdates = $0 })
        )
        .onReceive(updater.publisher(for: \.automaticallyChecksForUpdates)) { isOn = $0 }
    }
}
