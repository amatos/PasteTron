import KeyboardShortcuts
import Testing

@testable import Pastetron

@MainActor
struct GlobalShortcutTests {
    @Test func startsAsControlCommandV() {
        let shortcut = KeyboardShortcuts.Name.showHistory.initialShortcut
        #expect(shortcut?.key == .v)
        #expect(shortcut?.modifiers == [.control, .command])
    }
}
