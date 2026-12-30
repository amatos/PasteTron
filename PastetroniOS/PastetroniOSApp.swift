import SwiftUI

@main
struct PastetroniOSApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        WindowGroup { RootView() }
    }
}

/// Opens the history, and keeps it up to date while the app is in front.
struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var mirror: HistoryMirror?
    @State private var openingError: String?

    var body: some View {
        Group {
            if let mirror {
                if mirror.hasStarted {
                    HistoryView(mirror: mirror)
                } else {
                    WelcomeView(mirror: mirror)
                }
            } else if let openingError {
                ContentUnavailableView(
                    "Can't Open History", systemImage: "exclamationmark.triangle", description: Text(openingError))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: scenePhase) {
            switch scenePhase {
            case .active:
                // Not earlier, because iOS can start the app in the background while the device is locked,
                // when the file can't be read.
                if mirror == nil { open() }
                await mirror?.refreshRegularly()
            case .background:
                await mirror?.sendBeforeSuspension()
            default: break
            }
        }
    }

    private func open() {
        do {
            mirror = try HistoryMirror(
                container: MirrorDatabase.open(),
                cloud: CloudKitHistory.containerIdentifier.map(CloudKitHistory.init))
            openingError = nil
        } catch {
            openingError = error.localizedDescription
        }
    }
}
