import AppKit
import SwiftUI
import Testing

@testable import Pastetron

// Uses the focus like the other window tests, so it runs in their serialized suite.
extension HistoryPanelTests {
    /// Clears history in the real settings, and reads what the dialog says.
    @MainActor
    struct ClearHistoryDialogTests {
        enum Sync { case off, on, paused }

        @Test(arguments: [Sync.off, .on, .paused])
        func saysWhereHistoryIsRemovedAndRemovesItOnlyAfterConfirmation(state: Sync) async throws {
            let mac = try FakeMac()
            mac.copy("a")
            if state != .off { try await mac.sync.turnOn(limits: mac.settings.historyLimits) }
            if state == .paused { try mac.restart(asFreeVersion: true) }
            let window = NSWindow(
                contentViewController: NSHostingController(
                    rootView: SettingsView(settings: mac.settings, store: mac.store, sync: mac.sync)))
            window.isReleasedWhenClosed = false
            window.makeKeyAndOrderFront(nil)
            defer { window.close() }
            // Earlier tests can leave the app inactive, and SwiftUI ignores clicks then.
            NSApp.activate(ignoringOtherApps: true)
            try await waitUntil { NSApp.isActive && window.isKeyWindow }

            func answer(_ title: String) async throws {
                // SwiftUI draws the button itself, above the first switch, which gets its place at the right side
                // of the window after the first layout.
                var toggleFrame = CGRect.zero
                try await waitUntil {
                    guard let toggle = window.contentView?.first(NSSwitch.self) else { return false }
                    toggleFrame = toggle.convert(toggle.bounds, to: nil)
                    return toggleFrame.maxX > 400
                }
                click(CGPoint(x: 86, y: toggleFrame.midY + 96), in: window)
                try await waitUntil { window.attachedSheet != nil }
                let dialog = try #require(window.attachedSheet?.contentView)
                let texts = dialog.views(NSTextField.self).map(\.stringValue)
                let expected =
                    switch state {
                    case .off: "This removes all items from this Mac only. You can't undo this."
                    case .on:
                        "This removes all items from this Mac, from iCloud and from all your other devices. Sync stays on. You can't undo this."
                    case .paused:
                        "This removes all items from this Mac. They will also be removed from iCloud and from all your other devices when you open the App Store release again. You can't undo this."
                    }
                #expect(texts.contains(expected))
                #expect(try mac.texts() == ["a"])
                try #require(dialog.views(NSButton.self).first { $0.title == title }).performClick(nil)
                try await waitUntil { window.attachedSheet == nil }
            }

            try await answer("Cancel")
            try await Task.sleep(for: .milliseconds(300))
            #expect(try mac.texts() == ["a"])
            try await answer("Clear History")
            try await waitUntil { try mac.texts().isEmpty }
            #expect(mac.sync.isOn == (state == .on))
            if state == .paused {
                try mac.restart()
                await mac.check()
            }
            #expect(mac.cloud.records.compactMap(HistoryRecord.content).isEmpty)
        }
    }
}
