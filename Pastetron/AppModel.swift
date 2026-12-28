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
        NSApp.activate()
    }

    func showSettings() {
        windowActions?.openSettings()
        NSApp.activate()
    }

    /// Closes the side panel if it is open, and shows history otherwise.
    func toggleHistory() {
        if sidePanel.panel.isVisible {
            sidePanel.close()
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
