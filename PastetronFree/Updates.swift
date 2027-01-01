import Combine
import Sparkle
import SwiftUI

/// Updates with Sparkle, which only the free version contains.
enum Updates {
    /// Nil while this build has no feed address, because Sparkle would only show an error then.
    static let controller: SPUStandardUpdaterController? = {
        let controller = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        return controller.updater.feedURL == nil ? nil : controller
    }()

    /// For the menu of the menu bar icon. Sparkle turns it off while it is busy.
    static var menuItems: [NSMenuItem] {
        guard let controller else { return [] }
        let item = NSMenuItem(
            title: String(localized: "Check for Updates…"),
            action: #selector(SPUStandardUpdaterController.checkForUpdates), keyEquivalent: "")
        item.target = controller
        return [item]
    }
}

/// The item in the app menu.
struct CheckForUpdatesButton: View {
    @State private var canCheck = false

    var body: some View {
        if let controller = Updates.controller {
            Button("Check for Updates…") { controller.checkForUpdates(nil) }
                .disabled(!canCheck)
                .onReceive(controller.updater.publisher(for: \.canCheckForUpdates)) { canCheck = $0 }
        }
    }
}

/// Sparkle stores this setting, and also asks for it the second time the app opens.
struct AutomaticUpdateChecksToggle: View {
    @State private var isOn = false

    var body: some View {
        if let updater = Updates.controller?.updater {
            Toggle(
                "Automatically check for updates",
                isOn: Binding(get: { isOn }, set: { updater.automaticallyChecksForUpdates = $0 })
            )
            .onReceive(updater.publisher(for: \.automaticallyChecksForUpdates)) { isOn = $0 }
        }
    }
}
