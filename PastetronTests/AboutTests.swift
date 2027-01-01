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
            try await expectWindow(WindowID.about, from: appMenu, item: "About PasteTron")
        }

        @Test func menuBarIconMenuOpensTheAboutWindow() async throws {
            let menuBarItem = NSApp.windows.lazy.compactMap { $0.contentView.flatMap(menuBarItem) }.first
            try await expectWindow(
                WindowID.about, from: #require(menuBarItem).makeMenu(), item: "About PasteTron")
        }

        @Test func bothMenusOpenThePrivacyPolicy() async throws {
            let appMenu = try #require(NSApp.mainMenu?.items.first?.submenu)
            let menuBarItem = NSApp.windows.lazy.compactMap { $0.contentView.flatMap(menuBarItem) }.first
            for menu in [appMenu, try #require(menuBarItem).makeMenu()] {
                #expect(!menu.items.contains { $0.title.contains("Updates") })
                try await expectWindow(WindowID.privacyPolicy, from: menu, item: "Privacy Policy")
            }
        }

        @Test func theAppContainsThePrivacyPolicyWithoutMarkdownSyntax() {
            let blocks = PrivacyPolicyView.blocks
            #expect(blocks.first?.kind == .title)
            #expect(blocks.contains { $0.kind == .heading })
            #expect(blocks.contains { $0.kind == .bullet })
            for block in blocks {
                let text = String(block.text.characters)
                #expect(!["#", "**", "](", "`"].contains(where: text.contains) && !text.hasPrefix("- "))
                #expect(text.first?.isWhitespace == false)
            }
        }

        @Test func readsHeadingsBulletsAndLinks() {
            let blocks = MarkdownBlock.blocks(in: "# A\n\n## B\n\n- **C** d\n\n[E](https://example.com)\n")
            #expect(blocks.map(\.kind) == [.title, .heading, .bullet, .paragraph])
            #expect(blocks.map { String($0.text.characters) } == ["A", "B", "C d", "E"])
            #expect(blocks.last?.text.runs.first?.link == URL(string: "https://example.com"))
        }

        /// The link opens the file on the main branch, so moving it would break the link in every released app.
        @Test func privacyPolicyLinkMatchesAFileInTheRepository() {
            let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            let path = AppInfo.privacyPolicy.pathComponents.suffix(2).joined(separator: "/")
            #expect(FileManager.default.fileExists(atPath: repository.appending(path: path).path))
        }

        @Test func showsTheVersionAndBuildNumber() {
            let info = ["CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "45"]
            #expect(AppInfo.version(from: info) == "Version 1.2.3 (45)")
            #expect(AppInfo.version() != nil)
        }

        @Test func listsThirdPartyLibrariesWithTheirLicenses() {
            let licenses = AboutView.thirdPartyLicenses
            #expect(licenses.contains("KeyboardShortcuts"))
            #expect(licenses.contains("MIT License"))
            #expect(!licenses.contains("Sparkle"))
        }

        /// The running app's own menu bar item, found through its button.
        private func menuBarItem(in view: NSView) -> MenuBarItem? {
            (view as? NSStatusBarButton)?.target as? MenuBarItem
                ?? view.subviews.lazy.compactMap(menuBarItem).first
        }

        private func expectWindow(_ id: String, from menu: NSMenu, item: String) async throws {
            let index = try #require(menu.items.firstIndex { $0.title == item })
            menu.performActionForItem(at: index)

            var window: NSWindow?
            for _ in 0..<100 where window == nil {
                window = NSApp.windows.first { $0.identifier?.rawValue == id && $0.isVisible }
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(window).close()
        }
    }
}
