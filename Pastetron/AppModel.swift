import KeyboardShortcuts
import SwiftData
import SwiftUI
import os

/// Creates the app's parts and keeps capture and the history limits running.
final class AppModel {
    let settings: AppSettings
    let store: HistoryStore
    let monitor: ClipboardMonitor
    let sync: SyncController
    let sidePanel = SidePanelController()
    private var windowActions: WindowActions?
    private var windowToOpenOnceConnected: String?

    /// SwiftUI's actions for opening its windows, which only SwiftUI can provide.
    struct WindowActions {
        let openWindow: OpenWindowAction
        let dismissWindow: DismissWindowAction
        let openSettings: OpenSettingsAction
    }

    init() {
        settings = AppSettings()
        store = HistoryStore(container: Self.openHistory(), settings: settings)
        sync = SyncController(
            settings: settings, store: store,
            cloud: CloudKitStore.containerIdentifier.map(CloudKitStore.init))
        monitor = ClipboardMonitor(settings: settings, store: store)
        sidePanel.onCancel = { [unowned self] in closeSidePanel() }
        sync.isHistoryOpen = { [unowned self] in isHistoryOpen }
        KeyboardShortcuts.onKeyDown(for: .showHistory) { [unowned self] in toggleHistory() }

        Task { [monitor] in
            while true {
                monitor.check()
                try? await Task.sleep(for: .milliseconds(500), tolerance: .milliseconds(100))
            }
        }
        Task { [store] in
            while true {
                store.enforceLimits()
                try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))
            }
        }
        Task { [sync] in
            while true {
                await sync.checkIfDue()
                try? await Task.sleep(for: .seconds(15), tolerance: .seconds(5))
            }
        }
    }

    /// A menu bar app that crashes at launch shows nothing, so the user decides what happens instead.
    private static func openHistory() -> ModelContainer {
        do {
            return try HistoryDatabase.open()
        } catch {
            let logger = Logger(subsystem: "Pastetron", category: "history")
            logger.error("Could not open history: \(error)")
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = String(localized: "PasteTron can't open its history")
            let advice = String(
                localized: "You can start over with an empty history. The current one is kept in “Damaged History”.")
            let problem =
                HistoryDatabase.reason(for: error)
                ?? String(localized: "The history file may be damaged, or PasteTron may not be able to read it.")
            alert.informativeText = "\(problem)\n\n\(advice)"
            alert.addButton(withTitle: String(localized: "Start with Empty History"))
            alert.addButton(withTitle: String(localized: "Quit"))
            NSApplication.shared.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { exit(1) }
            do {
                try HistoryDatabase.moveAside()
            } catch {
                logger.error("Could not move history aside: \(error)")
            }
            return openHistory()
        }
    }

    func connect(_ actions: WindowActions) {
        windowActions = actions
        if let id = windowToOpenOnceConnected {
            windowToOpenOnceConnected = nil
            open(window: id)
        }
    }

    func showWelcome() {
        open(window: WindowID.welcome)
    }

    func showAbout() {
        open(window: WindowID.about)
    }

    func showPrivacyPolicy() {
        open(window: WindowID.privacyPolicy)
    }

    private func open(window id: String) {
        guard let windowActions else {
            windowToOpenOnceConnected = id
            return
        }
        windowActions.openWindow(id: id)
        bringForward { $0.identifier?.rawValue == id }
    }

    /// Plain `activate()` can be refused when a window is opened from the menu bar, which would leave
    /// the window behind the current app's windows and without keyboard input. SwiftUI also creates the
    /// window only after this turn of the run loop.
    func bringForward(_ isTarget: @escaping (NSWindow) -> Bool) {
        NSApp.activate(ignoringOtherApps: true)
        Task {
            guard let window = NSApp.windows.first(where: isTarget) else { return }
            window.orderFrontRegardless()
            window.makeKey()
        }
    }

    func closeHistoryWindow() {
        windowActions?.dismissWindow(id: WindowID.history)
        giveFocusBack()
    }

    /// Clicking the Dock icon activates the app, which the side panel alone doesn't.
    private func closeSidePanel() {
        sidePanel.close()
        if NSApp.isActive { giveFocusBack() }
    }

    /// Hiding the app gives focus back to the app the user was in, unless another window is open.
    private func giveFocusBack() {
        let isOtherWindowOpen = NSApp.windows.contains {
            $0.isVisible && $0.styleMask.contains(.titled) && $0.identifier?.rawValue != WindowID.history
        }
        if !isOtherWindowOpen { NSApp.hide(nil) }
    }

    func showSettings() {
        windowActions?.openSettings()
        bringForward { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }
    }

    private var isHistoryOpen: Bool {
        NSApp.windows.contains { $0.isVisible && isHistory($0) }
    }

    func isHistory(_ window: NSWindow) -> Bool {
        window === sidePanel.panel || window.identifier?.rawValue == WindowID.history
    }

    /// Closes history if it was open and in front when the menu bar icon or the global shortcut was
    /// pressed, and shows it otherwise. The press may already have taken focus from `windowLosingFocus`.
    func toggleHistory(windowLosingFocus: NSWindow? = nil) {
        let frontWindow = windowLosingFocus ?? NSApp.keyWindow
        // Losing focus has already closed the panel, but the app can still be in front.
        if sidePanel.panel.isVisible || windowLosingFocus === sidePanel.panel {
            closeSidePanel()
        } else if let frontWindow, frontWindow.isVisible, isHistory(frontWindow) {
            closeHistoryWindow()
        } else {
            showHistory()
        }
    }

    /// Opens history in the interface the user chose.
    func showHistory() {
        store.enforceLimits()
        switch settings.interfaceMode {
        case .sidePanel:
            windowActions?.dismissWindow(id: WindowID.history)
            sidePanel.show(
                historyView(onChoose: closeSidePanel),
                edge: settings.panelEdge,
                onShowAbout: showAbout,
                onShowSettings: showSettings
            )
        case .window:
            sidePanel.close()
            open(window: WindowID.history)
        }
        Task { await sync.checkIfDue() }
    }

    func historyView(onChoose: @escaping () -> Void = {}) -> some View {
        HistoryView(monitor: monitor, store: store, onChoose: onChoose)
            .modelContainer(store.container)
    }
}

enum WindowID {
    static let about = "about"
    static let history = "history"
    static let privacyPolicy = "privacyPolicy"
    static let welcome = "welcome"
}
