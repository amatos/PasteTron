import SwiftUI

@main
struct PastetronApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openSettings) private var openSettings

    private var model: AppModel { appDelegate.model }

    var body: some Scene {
        Window("Clipboard History", id: WindowID.history) {
            model.historyView(onChoose: model.closeHistoryWindow)
                .background {
                    // A keyboard shortcut works wherever the focus is, unlike `onExitCommand`.
                    Button("Close", action: model.closeHistoryWindow)
                        .keyboardShortcut(.cancelAction)
                        .hidden()
                }
                .frame(minWidth: 320, minHeight: 300)
        }
        .defaultSize(width: 420, height: 560)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        // The Window menu would open this window even if the user chose the side panel.
        .commandsRemoved()

        Window("Welcome to PasteTron", id: WindowID.welcome) {
            WelcomeView(monitor: model.monitor, settings: model.settings, onFinish: model.showHistory)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("About PasteTron", id: WindowID.about) {
            AboutView()
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About PasteTron", action: model.showAbout)
                #if SPARKLE
                    CheckForUpdatesButton()
                #endif
                Button("Privacy Policy", action: model.showPrivacyPolicy)
            }
            // There is no help book, so the default item would only show an error.
            CommandGroup(replacing: .help) {}
        }

        Window("Privacy Policy", id: WindowID.privacyPolicy) {
            PrivacyPolicyView()
                .frame(minWidth: 360, minHeight: 300)
        }
        .defaultSize(width: 560, height: 640)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        // The app menu already opens it.
        .commandsRemoved()

        Settings {
            SettingsView(settings: model.settings, store: model.store, sync: model.sync)
        }
        .onChange(of: true, initial: true) {
            model.connect(
                .init(openWindow: openWindow, dismissWindow: dismissWindow, openSettings: openSettings)
            )
        }
        .onChange(of: model.settings.placement, appDelegate.applyPlacement)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var menuBarItem: MenuBarItem?

    /// Shows history when the user opens the app, but not when macOS starts it at login.
    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarItem = MenuBarItem(model: model)
        applyPlacement()
        #if SPARKLE
            Updates.reminder.onChange = { [weak self] in self?.menuBarItem?.hasUpdate = $0 }
            Updates.controller.startUpdater()
        #endif
        if !model.settings.hasCompletedOnboarding {
            model.showWelcome()
        } else if !Self.isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent) {
            model.showHistory()
        }
    }

    func applyPlacement() {
        let placement = model.settings.placement
        menuBarItem?.statusItem.isVisible = placement.showsMenuBarIcon
        guard NSApp.activationPolicy() != placement.activationPolicy else { return }
        let window = NSApp.keyWindow
        NSApp.setActivationPolicy(placement.activationPolicy)
        guard let window else { return }
        // Losing the Dock icon deactivates the app, which would leave Settings behind other windows.
        Task {
            // shortcut: macOS doesn't say when it is done, and undoes an earlier activation. Raise this if focus is lost.
            try? await Task.sleep(for: .milliseconds(200))
            model.bringForward { $0 === window }
        }
    }

    /// Pastetron keeps recording when its windows are closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// macOS marks the "open application" event it sends to login items.
    static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// CloudKit sends a notification when another Mac changed something. History updates by itself, but
    /// the shared limits do not.
    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        Task { await model.sync.refresh() }
    }

    /// Opening the app again or clicking its Dock icon shows history, in case the menu bar icon is hidden
    /// or hard to find.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model.showHistory()
        return false
    }
}
