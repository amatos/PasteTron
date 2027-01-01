import AppKit
import SwiftUI
import Testing

@testable import Pastetron

// Uses the focus like the other window tests, so it runs in their serialized suite.
extension HistoryPanelTests {
    /// Turns sync off in the real settings, and reads what the dialog says. Whether it is fully readable
    /// needs a person.
    @MainActor
    struct TurnOffSyncDialogTests {
        @Test(arguments: [false, true])
        func mentionsRemovalsThatAreStillInICloud(isRemovedOffline: Bool) async throws {
            let mac = try FakeMac()
            mac.copy("secret")
            try await mac.sync.turnOn(limits: mac.settings.historyLimits)
            #expect(mac.cloud.records.count == 1)
            mac.cloud.isOffline = isRemovedOffline
            try mac.remove("secret")

            let window = NSWindow(
                contentViewController: NSHostingController(
                    rootView: SettingsView(settings: mac.settings, store: mac.store, sync: mac.sync)))
            window.isReleasedWhenClosed = false
            window.makeKeyAndOrderFront(nil)
            defer { window.close() }
            // The switch for longer history comes first.
            try await waitUntil { window.contentView?.views(NSSwitch.self).count ?? 0 > 1 }
            let toggle = try #require(window.contentView?.views(NSSwitch.self)[1])
            #expect(toggle.state == .on)
            toggle.performClick(nil)

            try await waitUntil { window.attachedSheet != nil }
            let dialog = try #require(window.attachedSheet?.contentView)
            let text = dialog.views(NSTextField.self).map(\.stringValue).joined(separator: "\n")
            #expect(text.contains("This Mac keeps its history either way."))
            #expect(text.contains("Removing iCloud data also turns sync off on your other devices."))
            #expect(text.contains("Some items that you removed are still in iCloud") == isRemovedOffline)
            try #require(dialog.views(NSButton.self).first { $0.title == "Cancel" }).performClick(nil)
            try await waitUntil { window.attachedSheet == nil }
            #expect(mac.sync.isOn)
        }
    }
}

extension NSView {
    fileprivate func views<View: NSView>(_ type: View.Type) -> [View] {
        ((self as? View).map { [$0] } ?? []) + subviews.flatMap { $0.views(type) }
    }
}
