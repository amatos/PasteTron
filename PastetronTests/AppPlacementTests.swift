import AppKit
import Testing

@testable import Pastetron

/// Changes the running app's own setting, so that the whole path to the icons is covered. This is part of
/// `HistoryPanelTests` because both need keyboard focus, so they can't run at the same time.
extension HistoryPanelTests {
    @Test func appliesEachPlacementRightAwayAndKeepsSettingsOpen() async throws {
        let buttons = NSApp.windows.compactMap { $0.contentView?.first(NSStatusBarButton.self) }
        let menuBarItem = try #require(buttons.first?.target as? MenuBarItem)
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

    private var settingsWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" && $0.isVisible }
    }
}
