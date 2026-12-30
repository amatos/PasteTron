import SwiftUI

@main
struct PastetroniOSApp: App {
    var body: some Scene {
        WindowGroup { RootView() }
    }
}

/// Opens the history, and hides it whenever the app is not in front.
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
        // iOS takes the picture for the app switcher after the app stops being active.
        .overlay { if scenePhase != .active { PrivacyCover() } }
        .task(id: scenePhase) {
            // iOS can start the app in the background while the device is locked, when the file can't be read.
            guard scenePhase == .active else { return }
            if mirror == nil { open() }
            await mirror?.refreshRegularly()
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

private struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            Image(systemName: "clipboard").font(.largeTitle).foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }
}
