import AppKit
import Testing

@testable import Pastetron

@MainActor
@Suite(.serialized)
final class FocusLossTrackerTests {
    private let history = NSWindow()
    private var isIconPressed = true
    private lazy var tracker = FocusLossTracker(
        tracks: { [history] in $0 === history }, isIconPressed: { [unowned self] in isIconPressed })

    init() { _ = tracker }

    private func loseFocus(_ window: NSWindow) {
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
    }

    private func click() -> NSWindow? {
        var result: NSWindow?
        tracker.handleClick { result = $0 }
        return result
    }

    @Test func reportsTheWindowThatLostFocusToThePress() {
        loseFocus(history)
        #expect(click() === history)
    }

    @Test func reportsEachLossOnlyOnce() {
        loseFocus(history)
        _ = click()
        #expect(click() == nil)
    }

    @Test func ignoresFocusLostWhileTheClickClosesHistory() {
        tracker.handleClick { _ in loseFocus(history) }
        #expect(click() == nil)
    }

    @Test func ignoresFocusLostToAnotherApp() {
        loseFocus(history)
        isIconPressed = false
        loseFocus(history)
        #expect(click() == nil)
    }

    @Test func ignoresOtherWindows() {
        loseFocus(NSWindow())
        #expect(click() == nil)
    }
}
