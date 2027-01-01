import AppKit
import SwiftUI
import Testing

@testable import Pastetron

@MainActor
@Suite(.serialized)
struct HistoryPanelTests {
    @Test func panelSitsOnTheChosenEdge() {
        let area = CGRect(x: 100, y: 50, width: 1000, height: 700)
        #expect(SidePanelController.frame(in: area, edge: .left) == CGRect(x: 100, y: 50, width: 340, height: 700))
        #expect(SidePanelController.frame(in: area, edge: .right) == CGRect(x: 760, y: 50, width: 340, height: 700))
    }

    @Test func onlyTheCornersAwayFromTheScreenEdgeAreRounded() {
        let area = CGRect(x: 0, y: 0, width: 340, height: 700)
        let leftCorners = [CGPoint(x: 1, y: 1), CGPoint(x: 1, y: 699)]
        let rightCorners = [CGPoint(x: 339, y: 1), CGPoint(x: 339, y: 699)]
        let onLeftEdge = PanelEdge.left.panelShape.path(in: area)
        let onRightEdge = PanelEdge.right.panelShape.path(in: area)
        for corner in leftCorners {
            #expect(onLeftEdge.contains(corner))
            #expect(!onRightEdge.contains(corner))
        }
        for corner in rightCorners {
            #expect(!onLeftEdge.contains(corner))
            #expect(onRightEdge.contains(corner))
        }
    }

    @Test func titleOpensTheAboutWindow() async throws {
        var aboutOpened = 0
        let (_, controller) = try await showPanel(onShowAbout: { aboutOpened += 1 })
        defer { controller.close() }
        click(CGPoint(x: SidePanelController.width / 2, y: controller.panel.frame.height - 20), in: controller.panel)
        try await waitUntil { aboutOpened == 1 }
    }

    @Test func gearButtonOpensSettings() async throws {
        var settingsOpened = 0
        let (_, controller) = try await showPanel(onShowSettings: { settingsOpened += 1 })
        defer { controller.close() }
        // The footer is 36 points high, with the button at its right end.
        click(CGPoint(x: SidePanelController.width - 22, y: 18), in: controller.panel)
        try await waitUntil { settingsOpened == 1 }
    }

    @Test func panelDoesNotActivateTheApp() {
        let panel = SidePanelController().panel
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.canBecomeKey)
    }

    @Test func deleteKeyRemovesTheSelectedItem() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        post([(.delete, 51)], in: controller.panel)
        try await waitUntil { try environment.items().map(\.text) == ["one"] }
    }

    @Test(arguments: [1, 2])
    func deleteKeyWorksWhileThePanelOpens(presses: Int) async throws {
        let (environment, controller) = try await showPanel(waitingForFocus: false)
        defer { controller.close() }
        post(Array(repeating: (.delete, 51), count: presses), in: controller.panel)
        try await waitUntil { try environment.items().map(\.text) == Array(["two", "one"].dropFirst(presses)) }
    }

    @Test func deleteKeyWorksAsSoonAsTheListHasTheFocus() async throws {
        let (environment, controller) = try await showPanel(waitingForFocus: false)
        defer { controller.close() }
        // SwiftUI learns about the focus a little later than AppKit.
        var isPosted = false
        let observation = controller.panel.observe(\.firstResponder) { panel, _ in
            MainActor.assumeIsolated {
                guard !isPosted, panel.firstResponder is NSTableView else { return }
                isPosted = true
                post([(.delete, 51)], in: panel)
            }
        }
        defer { observation.invalidate() }
        try await waitUntil { try environment.items().map(\.text) == ["one"] }
    }

    @Test func deleteKeyEditsASearchTypedWhileThePanelOpens() async throws {
        let (environment, controller) = try await showPanel(waitingForFocus: false)
        defer { controller.close() }
        post([("o", 31), (.delete, 51), ("n", 45)], in: controller.panel)
        try await waitUntil { searchText(in: controller.panel) == "n" }
        #expect(try environment.items().count == 2)
    }

    @Test func returnKeyCopiesTheSelectedItemAndCloses() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        press(.carriageReturn, code: 36, in: controller.panel)
        try await waitUntil { !controller.panel.isVisible }
        #expect(environment.pasteboard.string(forType: .string) == "two")
    }

    @Test func escapeKeyClosesThePanel() async throws {
        let (_, controller) = try await showPanel()
        defer { controller.close() }
        press(.escape, code: 53, in: controller.panel)
        try await waitUntil { !controller.panel.isVisible }
    }

    @Test func commandNumberCopiesTheMatchingItemAndCloses() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        #expect(pressCommand("2", code: 19, in: controller.panel))
        try await waitUntil { !controller.panel.isVisible }
        #expect(environment.pasteboard.string(forType: .string) == "one")
    }

    @Test func typingInTheListSearches() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        press("o", code: 31, in: controller.panel)
        try await waitUntil { searchText(in: controller.panel) == "o" }
        // This would replace the first letter if the field had selected it.
        press("n", code: 45, in: controller.panel)
        press("e", code: 14, in: controller.panel)
        try await waitUntil { searchText(in: controller.panel) == "one" }
        try await waitForResults(1, in: controller.panel)
        press(.carriageReturn, code: 36, in: controller.panel)
        try await waitUntil { !controller.panel.isVisible }
        #expect(environment.pasteboard.string(forType: .string) == "one")
    }

    @Test func typingAndPressingReturnFasterThanTheListUpdates() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        // Queued events arrive back to back, as when the app is busy while the user types.
        post([("o", 31), ("n", 45), ("e", 14), (.carriageReturn, 36)], in: controller.panel)
        try await waitUntil { !controller.panel.isVisible }
        #expect(environment.pasteboard.string(forType: .string) == "one")
    }

    @Test func digitSearchesInsteadOfCopying() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        press("2", code: 19, in: controller.panel)
        try await waitUntil { searchText(in: controller.panel) == "2" }
        #expect(controller.panel.isVisible)
        #expect(environment.pasteboard.string(forType: .string) == nil)
    }

    @Test func commandNumberCopiesTheMatchingSearchResult() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        press("n", code: 45, in: controller.panel)
        try await waitUntil { searchText(in: controller.panel) == "n" }
        try await waitForResults(1, in: controller.panel)
        #expect(pressCommand("1", code: 18, in: controller.panel))
        try await waitUntil { !controller.panel.isVisible }
        #expect(environment.pasteboard.string(forType: .string) == "one")
    }

    @Test func shorteningTheSearchBringsItemsBack() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        press("n", code: 45, in: controller.panel)
        try await waitUntil { searchText(in: controller.panel) == "n" }
        try await waitForResults(1, in: controller.panel)
        press(.delete, code: 51, in: controller.panel)
        try await waitUntil { searchText(in: controller.panel) == "" }
        try await waitForResults(2, in: controller.panel)
        press(.carriageReturn, code: 36, in: controller.panel)
        try await waitUntil { !controller.panel.isVisible }
        #expect(environment.pasteboard.string(forType: .string) == "two")
    }

    @Test func arrowKeysMoveTheSelectionFromTheSearchField() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        press("o", code: 31, in: controller.panel)
        try await waitUntil { searchText(in: controller.panel) == "o" }
        press("\u{F701}", code: 125, in: controller.panel)
        press(.carriageReturn, code: 36, in: controller.panel)
        try await waitUntil { !controller.panel.isVisible }
        #expect(environment.pasteboard.string(forType: .string) == "one")
    }

    @Test func arrowKeysInTheSearchFieldScrollToTheSelection() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        for number in 1...40 { environment.store.add(CapturedContent(text: "one \(number)")) }
        press("o", code: 31, in: controller.panel)
        try await waitUntil { searchText(in: controller.panel) == "o" }
        try await waitForResults(42, in: controller.panel)
        for _ in 1...41 { press("\u{F701}", code: 125, in: controller.panel) }
        try await waitUntil {
            guard let table = controller.panel.contentView?.firstTable else { return false }
            return table.selectedRow == 41 && table.rows(in: table.visibleRect).contains(41)
        }
    }

    @Test func commandFMovesToTheSearchFieldWhereDeleteKeepsTheItems() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        #expect(pressCommand("f", code: 3, in: controller.panel))
        try await waitUntil { searchText(in: controller.panel) == "" }
        press("o", code: 31, in: controller.panel)
        press(.delete, code: 51, in: controller.panel)
        try await waitUntil { searchText(in: controller.panel) == "" }
        #expect(try environment.items().count == 2)
    }

    @Test func commandZBringsTheRemovedItemBack() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        post([(.delete, 51)], in: controller.panel)
        try await waitUntil { try environment.items().map(\.text) == ["one"] }
        post([("z", 6)], modifiers: .command, in: controller.panel)
        try await waitUntil { try environment.items().map(\.text) == ["two", "one"] }
    }

    @Test func commandZUndoesTypingBeforeARemoval() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        try await checkThatTypingIsUndoneFirst(environment, in: controller.panel)
    }

    @Test func commandZWorksInTheWindow() async throws {
        let environment = try TestEnvironment()
        environment.store.add(CapturedContent(text: "one"), at: .now.addingTimeInterval(-60))
        environment.store.add(CapturedContent(text: "two"))
        let id = "undo-test"
        let scene = historyScene(environment, id: id)
        NSApp.addSceneRepresentation(scene)
        defer { scene.environment.dismissWindow(id: id) }
        scene.environment.openWindow(id: id)
        try await checkThatTypingIsUndoneFirst(environment, in: try await shownWindow(id: id))
    }

    private func checkThatTypingIsUndoneFirst(_ environment: TestEnvironment, in window: NSWindow) async throws {
        post([(.delete, 51)], in: window)
        try await waitUntil { try environment.items().map(\.text) == ["one"] }
        post([("o", 31)], in: window)
        try await waitUntil { searchText(in: window) == "o" }
        #expect(pressCommand("z", code: 6, in: window))
        try await waitUntil { searchText(in: window) == "" }
        #expect(try environment.items().map(\.text) == ["one"])
        #expect(pressCommand("z", code: 6, in: window))
        try await waitUntil { try environment.items().map(\.text) == ["two", "one"] }
        try await waitForResults(2, in: window)
    }

    @Test func escapeKeyClosesThePanelFromTheSearchField() async throws {
        let (_, controller) = try await showPanel()
        defer { controller.close() }
        press("o", code: 31, in: controller.panel)
        try await waitUntil { searchText(in: controller.panel) == "o" }
        press(.escape, code: 53, in: controller.panel)
        try await waitUntil { !controller.panel.isVisible }
    }

    @Test func panelKeepsItsSizeWhenAccessIsDenied() async throws {
        let (_, controller) = try await showPanel(accessBehavior: .alwaysDeny)
        defer { controller.close() }
        let area = try #require(controller.panel.screen).visibleFrame
        try await waitUntil { controller.panel.frame == SidePanelController.frame(in: area, edge: .right) }
    }

    @Test func reopeningTheWindowClearsTheSearchAndFocusesTheList() async throws {
        let environment = try TestEnvironment()
        environment.store.add(CapturedContent(text: "one"), at: .now.addingTimeInterval(-60))
        environment.store.add(CapturedContent(text: "two"))
        let id = "history-test"
        let scene = historyScene(environment, id: id)
        NSApp.addSceneRepresentation(scene)
        defer { scene.environment.dismissWindow(id: id) }
        func openWindow() async throws -> NSWindow {
            scene.environment.openWindow(id: id)
            return try await shownWindow(id: id)
        }

        let window = try await openWindow()
        press("n", code: 45, in: window)
        try await waitUntil { searchText(in: window) == "n" }
        try await waitForResults(1, in: window)
        scene.environment.dismissWindow(id: id)
        try await waitUntil { !window.isVisible }

        let reopened = try await openWindow()
        try await waitForResults(2, in: reopened)
        #expect(reopened.contentView?.first(NSSearchField.self)?.stringValue == "")
    }

    /// A scene of its own keeps the test away from the user's history.
    private func historyScene(
        _ environment: TestEnvironment, id: String
    ) -> NSHostingSceneRepresentation<some Scene> {
        NSHostingSceneRepresentation {
            Window("Test", id: id) {
                HistoryView(monitor: environment.monitor, store: environment.store, onChoose: {})
                    .modelContainer(environment.container)
            }
            .defaultLaunchBehavior(.suppressed)
            .restorationBehavior(.disabled)
        }
    }

    private func shownWindow(id: String) async throws -> NSWindow {
        try await waitUntil { NSApp.windows.contains { $0.identifier?.rawValue == id && $0.isVisible } }
        let window = try #require(NSApp.windows.first { $0.identifier?.rawValue == id && $0.isVisible })
        window.makeKeyAndOrderFront(nil)
        try await waitUntil { window.firstResponder is NSTableView }
        return window
    }

    private func showPanel(
        accessBehavior: NSPasteboard.AccessBehavior = .alwaysAllow,
        waitingForFocus: Bool = true,
        onShowAbout: @escaping () -> Void = {},
        onShowSettings: @escaping () -> Void = {}
    ) async throws -> (TestEnvironment, SidePanelController) {
        let environment = try TestEnvironment()
        environment.accessBehavior = accessBehavior
        environment.monitor.check()
        environment.store.add(CapturedContent(text: "one"), at: .now.addingTimeInterval(-60))
        environment.store.add(CapturedContent(text: "two"))
        let controller = SidePanelController()
        controller.show(
            HistoryView(monitor: environment.monitor, store: environment.store, onChoose: controller.close)
                .modelContainer(environment.container),
            edge: .right,
            onShowAbout: onShowAbout,
            onShowSettings: onShowSettings
        )
        if waitingForFocus { try await waitUntil { controller.panel.firstResponder is NSTableView } }
        return (environment, controller)
    }

    /// The text of the search field, or nil if it does not have focus.
    private func searchText(in window: NSWindow) -> String? {
        (window.firstResponder as? NSTextView)?.string
    }

    /// Returns whether a shortcut handled the key.
    private func pressCommand(_ key: Character, code: UInt16, in window: NSWindow) -> Bool {
        window.performKeyEquivalent(with: event(.keyDown, key, code: code, modifiers: .command, in: window))
    }

    private func press(_ key: Character, code: UInt16, in window: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            window.sendEvent(event(type, key, code: code, in: window))
        }
    }

    /// Queues keys like real ones, which pass through the app before they reach the window.
    private func post(
        _ keys: [(key: Character, code: UInt16)], modifiers: NSEvent.ModifierFlags = [], in window: NSWindow
    ) {
        for (key, code) in keys {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                NSApp.postEvent(event(type, key, code: code, modifiers: modifiers, in: window), atStart: false)
            }
        }
    }

    private func event(
        _ type: NSEvent.EventType, _ key: Character, code: UInt16, modifiers: NSEvent.ModifierFlags = [],
        in window: NSWindow
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: String(key),
            charactersIgnoringModifiers: String(key), isARepeat: false, keyCode: code)!
    }

    /// The list updates after the search field does.
    private func waitForResults(_ count: Int, in window: NSWindow) async throws {
        try await waitUntil {
            let table = window.contentView?.firstTable
            return table?.numberOfRows == count && table?.selectedRow == 0
        }
    }
}

extension NSView {
    fileprivate var firstTable: NSTableView? { first(NSTableView.self) }

    func first<View: NSView>(_ type: View.Type) -> View? {
        (self as? View) ?? subviews.lazy.compactMap { $0.first(type) }.first
    }
}

extension Character {
    fileprivate static let delete: Character = "\u{7F}"
    fileprivate static let carriageReturn: Character = "\r"
    fileprivate static let escape: Character = "\u{1B}"
}
