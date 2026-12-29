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

        Window("Welcome to Pastetron", id: WindowID.welcome) {
            WelcomeView(monitor: model.monitor, onFinish: model.showHistory)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("About Pastetron", id: WindowID.about) {
            AboutView()
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Pastetron", action: model.showAbout)
            }
        }

        Settings {
            SettingsView(settings: model.settings, store: model.store, sync: model.sync)
        }
        .onChange(of: true, initial: true) {
            model.connect(
                .init(openWindow: openWindow, dismissWindow: dismissWindow, openSettings: openSettings)
            )
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var menuBarItem: MenuBarItem?

    /// Shows history when the user opens the app, but not when macOS starts it at login.
    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarItem = MenuBarItem(model: model)
        if !model.settings.hasCompletedOnboarding {
            model.showWelcome()
        } else if !Self.isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent) {
            model.showHistory()
        }
    }

    /// Pastetron keeps recording from the menu bar when its windows are closed.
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

    /// Opening the app again shows history, in case the menu bar icon is hidden or hard to find.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model.showHistory()
        return false
    }
}
