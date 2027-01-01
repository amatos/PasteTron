import Foundation
import Testing

/// The tests are hosted by the app, so `Bundle.main` is Pastetron.app.
struct AppConfigurationTests {
    /// Only the name people see has a capital T. The bundle ID, the iCloud container and Pastetron.app keep the old spelling.
    @Test func showsTheStyledName() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "PasteTron")
    }

    @Test func runsAsMenuBarOnlyApp() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
    }

    @Test func targetsMacOS26() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String == "26.0")
    }

    /// The App Store doesn't allow apps that update themselves, so only the free version has Sparkle.
    @Test func containsNothingFromSparkle() {
        #expect(Bundle.main.infoDictionary?.keys.contains { $0.hasPrefix("SU") } == false)
        #expect(NSClassFromString("SPUUpdater") == nil)
    }
}
