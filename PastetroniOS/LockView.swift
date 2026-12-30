import SwiftUI

/// Takes the place of everything else while the app is locked.
struct LockView: View {
    let lock: AppLock

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ContentUnavailableView {
            Label("PasteTron Is Locked", systemImage: "lock")
        } description: {
            if let message = lock.errorMessage { Text(message) }
        } actions: {
            Button("Unlock") { Task { await lock.unlock() } }
                .buttonStyle(.borderedProminent)
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await lock.unlockOnce() }
        }
    }
}

struct PasscodeNeededView: View {
    var body: some View {
        ContentUnavailableView(
            "Passcode Needed", systemImage: "lock.open.trianglebadge.exclamationmark",
            description: Text(
                "Without a device passcode, iOS can't protect your clipboard history. Set one in the Settings app, then come back here."
            ))
    }
}
