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

    @Test func panelDoesNotActivateTheApp() {
        let panel = SidePanelController().panel
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.canBecomeKey)
    }

    @Test func deleteKeyRemovesTheSelectedItem() async throws {
        let (environment, controller) = try await showPanel()
        defer { controller.close() }
        press(.delete, code: 51, in: controller.panel)
        try await waitUntil { try environment.items().map(\.text) == ["one"] }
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
        // Without Command, a digit does nothing.
        press("2", code: 19, in: controller.panel)
        #expect(controller.panel.isVisible)
        #expect(environment.pasteboard.string(forType: .string) == nil)

        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: controller.panel.windowNumber,
                context: nil, characters: "2", charactersIgnoringModifiers: "2", isARepeat: false, keyCode: 19))
        #expect(controller.panel.performKeyEquivalent(with: event))
        try await waitUntil { !controller.panel.isVisible }
        #expect(environment.pasteboard.string(forType: .string) == "one")
    }

    @Test func panelKeepsItsSizeWhenAccessIsDenied() async throws {
        let (_, controller) = try await showPanel(accessBehavior: .alwaysDeny)
        defer { controller.close() }
        let area = try #require(controller.panel.screen).visibleFrame
        try await waitUntil { controller.panel.frame == SidePanelController.frame(in: area, edge: .right) }
    }

    private func showPanel(
        accessBehavior: NSPasteboard.AccessBehavior = .alwaysAllow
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
            edge: .right
        )
        try await waitUntil { controller.panel.firstResponder is NSTableView }
        return (environment, controller)
    }

    private func press(_ key: Character, code: UInt16, in window: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: String(key),
                charactersIgnoringModifiers: String(key), isARepeat: false, keyCode: code)
            window.sendEvent(event!)
        }
    }

    private func waitUntil(
        _ condition: () throws -> Bool, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        for _ in 0..<100 {
            if try condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        Issue.record("Timed out", sourceLocation: sourceLocation)
    }
}

extension Character {
    fileprivate static let delete: Character = "\u{7F}"
    fileprivate static let carriageReturn: Character = "\r"
    fileprivate static let escape: Character = "\u{1B}"
}
