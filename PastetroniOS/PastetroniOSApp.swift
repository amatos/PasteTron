import SwiftUI

@main
struct PastetroniOSApp: App {
    var body: some Scene {
        WindowGroup {
            // Issue #29 replaces this with the history.
            ContentUnavailableView("PasteTron", systemImage: "clipboard")
        }
    }
}
