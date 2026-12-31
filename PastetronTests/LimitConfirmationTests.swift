import AppKit
import SwiftUI
import Testing

@testable import Pastetron

// Both use the focus, so they must not run at the same time. The outer suite is serialized.
extension HistoryPanelTests {
    /// Clicks through the real settings, with items that are 0, 2 and 10 days old.
    @MainActor
    struct LimitConfirmationTests {
        private let mac: FakeMac
        private let window: NSWindow

        init() async throws {
            mac = try FakeMac()
            mac.settings.historyLimits.days = 30
            for (text, age) in [("ten days", 10.0), ("two days", 2), ("new", 0)] {
                mac.copy(text, at: .now.addingTimeInterval(-age * 24 * 60 * 60))
            }
            window = NSWindow(
                contentViewController: NSHostingController(
                    rootView: SettingsView(settings: mac.settings, store: mac.store, sync: mac.sync)))
            window.isReleasedWhenClosed = false
            window.makeKeyAndOrderFront(nil)
        }

        @Test func cancelKeepsLongerHistoryAndEveryItem() async throws {
            defer { window.close() }
            try await turnOffLongerHistory()
            try await answer("Cancel", itemCount: 2)
            // New limits apply shortly after the dialog closes, so a wrong deletion would come late.
            try await Task.sleep(for: .milliseconds(500))
            #expect(mac.settings.historyLimits.days == 30)
            #expect(try mac.texts() == ["new", "two days", "ten days"])
            #expect(window.contentView?.first(NSSwitch.self)?.state == .on)
        }

        @Test func deleteTurnsLongerHistoryOffAndRemovesOnlyOlderItems() async throws {
            defer { window.close() }
            try await turnOffLongerHistory()
            try await answer("Delete", itemCount: 2)
            try await waitUntil { try mac.texts() == ["new"] }
            #expect(mac.settings.historyLimits.days == AppSettings.defaultHistoryDays)
        }

        @Test func shorterPeriodRemovesOnlyItemsOlderThanIt() async throws {
            defer { window.close() }
            try await choosePeriod("7 days")
            try await answer("Delete", itemCount: 1)
            try await waitUntil { try mac.texts() == ["new", "two days"] }
            #expect(mac.settings.historyLimits.days == 7)
        }

        @Test func confirmationMentionsAllDevicesWhileHistorySyncs() async throws {
            defer { window.close() }
            try await mac.sync.turnOn(limits: mac.settings.historyLimits)
            try await turnOffLongerHistory()
            try await answer("Delete", itemCount: 2, consequence: "deleted from history on all your synced devices")
            try await waitUntil { try mac.texts() == ["new"] }
            #expect(mac.cloud.state?.limits?.days == AppSettings.defaultHistoryDays)
        }

        private func turnOffLongerHistory() async throws {
            // The first switch in the settings.
            try await waitUntil { window.contentView?.first(NSSwitch.self)?.state == .on }
            window.contentView?.first(NSSwitch.self)?.performClick(nil)
        }

        private func choosePeriod(_ title: String) async throws {
            // The switch gets its place at the right side of the window after the first layout.
            var toggleFrame = CGRect.zero
            try await waitUntil {
                guard let toggle = window.contentView?.first(NSSwitch.self) else { return false }
                toggleFrame = toggle.convert(toggle.bounds, to: nil)
                return toggleFrame.maxX > 400
            }
            var isChosen = false
            // An open menu blocks its caller, and can only be closed once it has started to track the mouse.
            let observer = NotificationCenter.default.addObserver(
                forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
            ) { notification in
                // AppKit posts this on the main thread.
                nonisolated(unsafe) let object = notification.object
                RunLoop.main.perform(inModes: [.common]) {
                    MainActor.assumeIsolated {
                        guard let menu = object as? NSMenu else { return }
                        menu.cancelTrackingWithoutAnimation()
                        let index = menu.indexOfItem(withTitle: title)
                        guard index >= 0 else { return }
                        isChosen = true
                        menu.performActionForItem(at: index)
                    }
                }
            }
            defer { NotificationCenter.default.removeObserver(observer) }
            // SwiftUI draws the picker itself, in the row below the switch.
            click(CGPoint(x: toggleFrame.midX, y: toggleFrame.midY - 38), in: window)
            try await waitUntil { isChosen }
        }

        /// Checks what the confirmation says, that nothing was deleted yet, and presses one of its buttons.
        private func answer(
            _ title: String, itemCount: Int, consequence: String = "deleted from history"
        ) async throws {
            try await waitUntil { window.attachedSheet != nil }
            let dialog = try #require(window.attachedSheet?.contentView)
            let texts = dialog.all(NSTextField.self).map(\.stringValue)
            #expect(texts.contains("Items outside the new limit: \(itemCount). They will be \(consequence)."))
            #expect(try mac.items().count == 3)
            #expect(mac.settings.historyLimits.days == 30)
            try #require(dialog.all(NSButton.self).first { $0.title == title }).performClick(nil)
            try await waitUntil { window.attachedSheet == nil }
        }
    }
}

extension NSView {
    fileprivate func all<View: NSView>(_ type: View.Type) -> [View] {
        ((self as? View).map { [$0] } ?? []) + subviews.flatMap { $0.all(type) }
    }
}
