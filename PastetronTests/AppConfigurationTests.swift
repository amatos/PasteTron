import Foundation
import Testing

/// The tests are hosted by the app, so `Bundle.main` is Pastetron.app.
struct AppConfigurationTests {
    @Test func runsAsMenuBarOnlyApp() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
    }

    @Test func targetsMacOS27() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String == "27.0")
    }
}
