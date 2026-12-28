import AppKit
import Testing

@testable import Pastetron

@MainActor
struct MenuBarItemTests {
    private func click(_ type: NSEvent.EventType, _ modifiers: NSEvent.ModifierFlags = []) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1)
    }

    @Test func onlyRightClickAndControlClickOpenTheMenu() {
        #expect(!MenuBarItem.opensMenu(for: click(.leftMouseUp)))
        #expect(!MenuBarItem.opensMenu(for: click(.leftMouseUp, .command)))
        #expect(!MenuBarItem.opensMenu(for: nil))
        #expect(MenuBarItem.opensMenu(for: click(.rightMouseUp)))
        #expect(MenuBarItem.opensMenu(for: click(.leftMouseUp, .control)))
    }
}
