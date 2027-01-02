import Combine
import Sparkle
import SwiftUI

/// Updates with Sparkle, which only the free version contains.
enum Updates {
    /// Sparkle doesn't keep its delegate alive.
    static let reminder = UpdateReminder()
    static let controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: nil, userDriverDelegate: reminder)

    /// For the menu of the menu bar icon. Sparkle turns it off while it is busy.
    static var menuItem: NSMenuItem {
        let item = NSMenuItem(
            title: String(localized: "Check for Updates…"),
            action: #selector(SPUStandardUpdaterController.checkForUpdates), keyEquivalent: "")
        item.target = controller
        item.badge = reminder.isWaiting ? .updates(count: 1) : nil
        return item
    }
}

/// Knows whether an update found in the background still waits for the user to see it.
final class UpdateReminder: NSObject, SPUStandardUserDriverDelegate {
    var onChange: (Bool) -> Void = { _ in }
    private(set) var isWaiting = false {
        didSet { onChange(isWaiting) }
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        isWaiting = !state.userInitiated
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) { isWaiting = false }
    func standardUserDriverWillFinishUpdateSession() { isWaiting = false }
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
