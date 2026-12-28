import Foundation
import Testing

@testable import Pastetron

@MainActor
struct AppSettingsTests {
    private let suiteName = UUID().uuidString
    private var defaults: UserDefaults { UserDefaults(suiteName: suiteName)! }

    @Test func startsWithSafeDefaults() {
        let settings = AppSettings(defaults: defaults)
        #expect(!settings.hasCompletedOnboarding)
        #expect(settings.interfaceMode == .sidePanel)
        #expect(settings.panelEdge == .right)
        #expect(settings.ignoredApps == AppSettings.defaultIgnoredApps)
    }

    @Test func remembersChanges() {
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let settings = AppSettings(defaults: defaults)
        settings.hasCompletedOnboarding = true
        settings.interfaceMode = .window
        settings.panelEdge = .left
        settings.ignoreApp("com.example.app")
        settings.ignoreApp("com.example.app")
        AppSettings.defaultIgnoredApps.forEach(settings.stopIgnoringApp)

        // The test scheme overrides this value at launch, so check what was stored.
        let stored = UserDefaults.standard.persistentDomain(forName: suiteName)
        #expect(stored?["hasCompletedOnboarding"] as? Bool == true)

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.interfaceMode == .window)
        #expect(reloaded.panelEdge == .left)
        #expect(reloaded.ignoredApps == ["com.example.app"])
    }
}
