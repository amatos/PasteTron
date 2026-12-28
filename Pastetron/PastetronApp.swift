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
                model.openWindow = openWindow
                model.dismissWindow = dismissWindow
            }
    }
}
