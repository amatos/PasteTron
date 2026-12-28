import SwiftUI

@main
struct PastetronApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra("Pastetron", systemImage: "clipboard") {
            MenuContent(model: model)
        }

        Window("Clipboard History", id: WindowID.history) {
            model.historyView()
                .frame(minWidth: 320, minHeight: 300)
        }
        .defaultSize(width: 420, height: 560)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("Welcome to Pastetron", id: WindowID.welcome) {
            WelcomeView(monitor: model.monitor)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(model.settings.hasCompletedOnboarding ? .suppressed : .presented)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView(settings: model.settings)
        }
    }
}
