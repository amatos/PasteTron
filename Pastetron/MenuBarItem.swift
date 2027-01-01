import AppKit

/// The menu bar icon. A click shows history, and a right-click or Control-click opens a menu.
/// SwiftUI's `MenuBarExtra` can't tell these clicks apart.
final class MenuBarItem: NSObject {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let model: AppModel
    private lazy var focusLoss = FocusLossTracker(
        tracks: { [model] in model.isHistory($0) },
        isIconPressed: { [statusItem] in
            NSEvent.pressedMouseButtons & 1 != 0
                && statusItem.button?.window?.frame.contains(NSEvent.mouseLocation) == true
        }
    )

    init(model: AppModel) {
        self.model = model
        super.init()
        _ = focusLoss
        let button = statusItem.button
        button?.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "PasteTron")
        button?.toolTip = "PasteTron"
        button?.target = self
        button?.action = #selector(handleClick)
        button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    static func opensMenu(for event: NSEvent?) -> Bool {
        guard let event else { return false }
        return event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        if model.monitor.access != .allowed {
            menu.addItem(item("Clipboard Access Needed…", #selector(showWelcome)))
            menu.addItem(.separator())
        }
        menu.addItem(item("Show History", #selector(showHistory)))
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        menu.addItem(item("About PasteTron", #selector(showAbout)))
        #if SPARKLE
            Updates.menuItems.forEach(menu.addItem)
        #endif
        menu.addItem(item("Privacy Policy", #selector(showPrivacyPolicy)))
        menu.addItem(.separator())
        menu.addItem(item("Quit PasteTron", #selector(quit), key: "q"))
        return menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func handleClick() {
        guard Self.opensMenu(for: NSApp.currentEvent) else {
            focusLoss.handleClick(model.toggleHistory)
            return
        }
        // While a menu is assigned, every click opens it, so it is only assigned for this one.
        statusItem.menu = makeMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func showWelcome() { model.showWelcome() }
    @objc private func showHistory() { model.showHistory() }
    @objc private func showSettings() { model.showSettings() }
    @objc private func showAbout() { model.showAbout() }
    @objc private func showPrivacyPolicy() { model.showPrivacyPolicy() }
    @objc private func quit() { NSApp.terminate(nil) }
}
