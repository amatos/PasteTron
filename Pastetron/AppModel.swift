import SwiftData
import SwiftUI

/// Creates the app's parts and keeps capture and expiry running.
final class AppModel {
    let settings: AppSettings
    let store: HistoryStore
    let monitor: ClipboardMonitor
    let container: ModelContainer
    let sidePanel = SidePanelController()
    /// Only views can open SwiftUI windows, so the menu bar icon provides these when it appears.
    var openWindow: OpenWindowAction?
    var dismissWindow: DismissWindowAction?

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
            openWindow?(id: WindowID.history)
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
