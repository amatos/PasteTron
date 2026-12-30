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
    @State private var lock: AppLock?
    @State private var draft = EntryDraft()
    @State private var openingError: String?

    var body: some View {
        Group {
            if let mirror, let lock {
                if lock.method == nil {
                    PasscodeNeededView()
                } else if !mirror.hasStarted {
                    WelcomeView(mirror: mirror, lock: lock)
                } else if lock.isLocked {
                    LockView(lock: lock)
                } else {
                    HistoryView(mirror: mirror, lock: lock, draft: draft)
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
                lock?.updateMethod()
                // Without a passcode, iOS doesn't protect what would be downloaded.
                if lock?.method != nil { await mirror?.refreshRegularly() }
            case .background:
                lock?.lock()
                await mirror?.sendBeforeSuspension()
            default: break
            }
        }
    }

    private func open() {
        do {
            let mirror = try HistoryMirror(
                container: MirrorDatabase.open(),
                cloud: CloudKitHistory.containerIdentifier.map(CloudKitHistory.init))
            lock = AppLock(mirror: mirror)
            self.mirror = mirror
            openingError = nil
        } catch {
            openingError = error.localizedDescription
        }
    }
}
