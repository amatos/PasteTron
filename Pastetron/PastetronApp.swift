import SwiftUI

@main
struct PastetronApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    private var model: AppModel { appDelegate.model }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            MenuBarIcon(model: model)
        }

        Window("Clipboard History", id: WindowID.history) {
            model.historyView()
                .frame(minWidth: 320, minHeight: 300)
        }
        .defaultSize(width: 420, height: 560)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("Welcome to Pastetron", id: WindowID.welcome) {
            WelcomeView(monitor: model.monitor, onFinish: model.showHistory)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(model.settings.hasCompletedOnboarding ? .suppressed : .presented)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView(settings: model.settings)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    /// Shows history when the user opens the app, but not when macOS starts it at login.
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Until setup is complete, the welcome window appears instead.
        guard model.settings.hasCompletedOnboarding,
            !Self.isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent)
        else { return }
        model.showHistory()
    }

    /// macOS marks the "open application" event it sends to login items.
    static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// Opening the app again shows history, in case the menu bar icon is hidden or hard to find.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model.showHistory()
        return false
    }
}

private struct MenuBarIcon: View {
    let model: AppModel

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Label("Pastetron", systemImage: "clipboard")
            .onAppear {
                model.connect(openWindow: openWindow, dismissWindow: dismissWindow)
            }
    }
}
