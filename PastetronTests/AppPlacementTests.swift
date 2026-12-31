import AppKit
import Testing

@testable import Pastetron

/// Changes the running app's own setting, so that the whole path to the icons is covered. This is part of
/// `HistoryPanelTests` because both need keyboard focus, so they can't run at the same time.
extension HistoryPanelTests {
    @Test func appliesEachPlacementRightAwayAndKeepsSettingsOpen() async throws {
        let menuBarItem = try runningMenuBarItem()
        let settings = menuBarItem.model.settings
        #expect(NSApp.activationPolicy() == .accessory)
        #expect(menuBarItem.statusItem.isVisible)

        menuBarItem.model.showSettings()
        defer {
            settings.placement = .menuBar
            settingsWindow?.close()
        }
        try await waitUntil { settingsWindow?.isKeyWindow == true }
        // This would open a window even if the user chose the side panel.
        #expect(NSApp.windowsMenu?.items.contains { $0.title == "Clipboard History" } == false)

        let expected: [(AppPlacement, NSApplication.ActivationPolicy, Bool)] = [
            (.dock, .regular, false), (.menuBarAndDock, .regular, true), (.dock, .regular, false),
            (.menuBar, .accessory, true),
        ]
        for (placement, policy, showsIcon) in expected {
            settings.placement = placement
            try await waitUntil {
                NSApp.activationPolicy() == policy && menuBarItem.statusItem.isVisible == showsIcon
            }
            // macOS deactivates the app a moment later, if it does.
            try await Task.sleep(for: .milliseconds(500))
            #expect(settingsWindow != nil)
            #expect(NSApp.isActive)
        }
    }

    /// A click on the Dock icon activates the app, unlike a click on the menu bar icon.
    @Test func closingTheSidePanelGivesFocusBackAfterADockClick() async throws {
        let model = try runningMenuBarItem().model
        let panel = model.sidePanel.panel
        defer {
            model.sidePanel.close()
            NSApp.unhide(nil)
        }
        // The test host opens it at launch, and another open window keeps the focus.
        NSApp.windows.first { $0.identifier?.rawValue == WindowID.welcome }?.close()
        NSApp.activate(ignoringOtherApps: true)
        try await waitUntil { NSApp.isActive }
        model.showHistory()
        try await waitUntil { panel.isKeyWindow }
        panel.cancelOperation(nil)
        try await waitUntil { !NSApp.isActive }

        // The menu bar icon takes the focus first, which closes the panel.
        NSApp.activate(ignoringOtherApps: true)
        try await waitUntil { NSApp.isActive }
        model.sidePanel.close()
        model.toggleHistory(windowLosingFocus: panel)
        try await waitUntil { !NSApp.isActive }

        // The app is hidden now, which must not keep the panel off the screen.
        #expect(NSApp.isHidden)
        model.showHistory()
        try await waitUntil {
            let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]]
            return windows?.contains { $0[kCGWindowNumber] as? Int == panel.windowNumber } == true
        }
    }

    private func runningMenuBarItem() throws -> MenuBarItem {
        let buttons = NSApp.windows.compactMap { $0.contentView?.first(NSStatusBarButton.self) }
        return try #require(buttons.first?.target as? MenuBarItem)
    }

    private var settingsWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" && $0.isVisible }
    }
}
