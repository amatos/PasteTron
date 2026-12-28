import SwiftData
import SwiftUI

/// Creates the app's parts and keeps capture and expiry running.
final class AppModel {
    let settings: AppSettings
    let store: HistoryStore
    let monitor: ClipboardMonitor
    let container: ModelContainer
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
        do {
            container = try ModelContainer(
                for: ClipboardItem.self,
                configurations: ModelConfiguration(cloudKitDatabase: .none)
            )
        } catch {
            fatalError("Could not open the history database: \(error)")
        }
        settings = AppSettings()
        store = HistoryStore(context: container.mainContext)
        monitor = ClipboardMonitor(settings: settings, store: store)

        Task { [monitor] in
            while true {
                monitor.check()
                try? await Task.sleep(for: .milliseconds(500), tolerance: .milliseconds(100))
            }
        }
        Task { [store] in
            while true {
                store.removeExpired()
                try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))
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

    /// Closes history if it is open and in front, and shows it otherwise.
    func toggleHistory() {
        if sidePanel.panel.isVisible {
            sidePanel.close()
        } else if NSApp.keyWindow?.identifier?.rawValue == WindowID.history {
            closeHistoryWindow()
        } else {
            showHistory()
        }
    }

    /// Opens history in the interface the user chose.
    func showHistory() {
        store.removeExpired()
        switch settings.interfaceMode {
        case .sidePanel:
            windowActions?.dismissWindow(id: WindowID.history)
            sidePanel.show(
                historyView(onChoose: sidePanel.close),
                edge: settings.panelEdge
            )
        case .window:
            sidePanel.close()
            open(window: WindowID.history)
        }
    }

    func historyView(onChoose: @escaping () -> Void = {}) -> some View {
        HistoryView(monitor: monitor, store: store, onChoose: onChoose)
            .modelContainer(container)
    }
}

enum WindowID {
    static let history = "history"
    static let welcome = "welcome"
}
