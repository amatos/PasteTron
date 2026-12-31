import AppKit
import Testing

@testable import Pastetron

// These use the focus, so they must not run at the same time as the others. The outer suite is serialized.
extension HistoryPanelTests {
    @MainActor
    struct AboutTests {
        @Test func appMenuOpensTheAboutWindow() async throws {
            let appMenu = try #require(NSApp.mainMenu?.items.first?.submenu)
            #expect(appMenu.items.count { $0.title.hasPrefix("About") } == 1)
            try await expectAboutWindow(from: appMenu)
        }

        @Test func menuBarIconMenuOpensTheAboutWindow() async throws {
            let menuBarItem = NSApp.windows.lazy.compactMap { $0.contentView.flatMap(menuBarItem) }.first
            try await expectAboutWindow(from: #require(menuBarItem).makeMenu())
        }

        @Test func showsTheVersionAndBuildNumber() {
            let info = ["CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "45"]
            #expect(AppInfo.version(from: info) == "Version 1.2.3 (45)")
            #expect(AppInfo.version() != nil)
        }

        @Test func listsThirdPartyLibrariesWithTheirLicenses() throws {
            let licenses = try #require(AboutView.thirdPartyLicenses)
            #expect(licenses.contains("KeyboardShortcuts"))
            #expect(licenses.contains("MIT License"))
        }

        /// The running app's own menu bar item, found through its button.
        private func menuBarItem(in view: NSView) -> MenuBarItem? {
            (view as? NSStatusBarButton)?.target as? MenuBarItem
                ?? view.subviews.lazy.compactMap(menuBarItem).first
        }

        private func expectAboutWindow(from menu: NSMenu) async throws {
            let index = try #require(menu.items.firstIndex { $0.title == "About PasteTron" })
            menu.performActionForItem(at: index)

            var window: NSWindow?
            for _ in 0..<100 where window == nil {
                window = NSApp.windows.first { $0.identifier?.rawValue == WindowID.about && $0.isVisible }
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(window).close()
        }
    }
}
