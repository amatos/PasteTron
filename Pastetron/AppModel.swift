import SwiftData
import SwiftUI

/// Creates the app's parts and keeps capture and expiry running.
final class AppModel {
    let settings: AppSettings
    let store: HistoryStore
    let monitor: ClipboardMonitor
    let container: ModelContainer
    let sidePanel = SidePanelController()
    private var openWindow: OpenWindowAction?
    private var dismissWindow: DismissWindowAction?
    private var opensWindowOnceConnected = false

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

    /// Only views can open SwiftUI windows, so the menu bar icon provides these when it appears.
    func connect(openWindow: OpenWindowAction, dismissWindow: DismissWindowAction) {
        self.openWindow = openWindow
        self.dismissWindow = dismissWindow
        if opensWindowOnceConnected {
            opensWindowOnceConnected = false
            showHistory()
        }
    }

    /// Opens history in the interface the user chose.
    func showHistory() {
        store.removeExpired()
        switch settings.interfaceMode {
        case .sidePanel:
            dismissWindow?(id: WindowID.history)
            sidePanel.show(
                historyView(onChoose: sidePanel.close),
                edge: settings.panelEdge
            )
        case .window:
            sidePanel.close()
            guard let openWindow else {
                opensWindowOnceConnected = true
                return
            }
            openWindow(id: WindowID.history)
            NSApp.activate()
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
