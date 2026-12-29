import KeyboardShortcuts
import SwiftData
import SwiftUI

/// Creates the app's parts and keeps capture and the history limits running.
final class AppModel {
    let settings: AppSettings
    let store: HistoryStore
    let monitor: ClipboardMonitor
    let database: HistoryDatabase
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
        let cloudContainer = CloudKitStore.containerIdentifier
        do {
            database = try HistoryDatabase(settings: settings, cloudContainer: cloudContainer)
        } catch {
            fatalError("Could not open the history database: \(error)")
        }
        store = HistoryStore(context: database.container.mainContext, settings: settings)
        sync = SyncController(
            settings: settings, store: store, database: database,
            cloud: cloudContainer.map(CloudKitStore.init))
        monitor = ClipboardMonitor(settings: settings, store: store)
        sync.isHistoryOpen = { [unowned self] in isHistoryOpen }
        sync.closeHistory = { [unowned self] in
            sidePanel.close()
            windowActions?.dismissWindow(id: WindowID.history)
        }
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
                await sync.refresh()
                // Until the first answer from iCloud, history is not syncing yet.
                let interval = sync.isOn && !sync.isConnected ? 15 : 300
                try? await Task.sleep(for: .seconds(interval), tolerance: .seconds(5))
            }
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
    private func bringForward(_ isTarget: @escaping (NSWindow) -> Bool) {
        NSApp.activate(ignoringOtherApps: true)
        Task {
            guard let window = NSApp.windows.first(where: isTarget) else { return }
            window.orderFrontRegardless()
            window.makeKey()
        }
    }

    func closeHistoryWindow() {
        windowActions?.dismissWindow(id: WindowID.history)
        // Hiding the app gives focus back to the app the user was in, unless another window is open.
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
        if sidePanel.panel.isVisible {
            sidePanel.close()
        } else if windowLosingFocus === sidePanel.panel {
            // Losing focus has already closed the panel.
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
                historyView(onChoose: sidePanel.close),
                edge: settings.panelEdge,
                onShowAbout: showAbout,
                onShowSettings: showSettings
            )
        case .window:
            sidePanel.close()
            open(window: WindowID.history)
        }
    }

    func historyView(onChoose: @escaping () -> Void = {}) -> some View {
        HistoryView(monitor: monitor, store: store, onChoose: onChoose)
            .modelContainer(database.container)
            // The items on screen belong to the database that was open before.
            .id(ObjectIdentifier(database.container))
    }
}

enum WindowID {
    static let about = "about"
    static let history = "history"
    static let welcome = "welcome"
}
