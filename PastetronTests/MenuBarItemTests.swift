import AppKit
import Testing

@testable import Pastetron

@MainActor
struct MenuBarItemTests {
    /// The running app's own menu bar item, found through its button.
    static func running() throws -> MenuBarItem {
        func item(in view: NSView) -> MenuBarItem? {
            (view as? NSStatusBarButton)?.target as? MenuBarItem ?? view.subviews.lazy.compactMap(item).first
        }
        return try #require(NSApp.windows.lazy.compactMap { $0.contentView.flatMap(item) }.first)
    }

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

    @Test func marksTheIconWhileAnUpdateIsWaiting() throws {
        let item = try Self.running()
        defer { item.hasUpdate = false }
        let button = try #require(item.statusItem.button)
        let plain = try #require(button.image?.tiffRepresentation)
        #expect(button.toolTip == "PasteTron")

        item.hasUpdate = true
        #expect(button.image?.tiffRepresentation != plain)
        #expect(button.image?.isTemplate == true)
        #expect(button.image?.accessibilityDescription == "PasteTron, update available")
        #expect(button.toolTip == "PasteTron, update available")

        item.hasUpdate = false
        #expect(button.image?.tiffRepresentation == plain)
        #expect(button.toolTip == "PasteTron")
    }
}
