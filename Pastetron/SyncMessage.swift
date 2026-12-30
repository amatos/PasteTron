import AppKit
import SwiftUI

/// A problem with iCloud, and how to fix it if System Settings can.
struct SyncMessage: Equatable {
    enum Action { case turnOn, delete }

    let text: String
    /// What to do in System Settings. Empty if that would not help.
    var steps: [String] = []

    /// Sync stopped because the user signed out of iCloud, or turned it off for Pastetron.
    static let accessLost = SyncMessage(
        text: String(
            localized: "Sync was turned off because PasteTron can't use iCloud. This Mac kept its history."),
        steps: steps(before: .turnOn)
    )
}

extension SyncMessage {
    /// Explains why something that the user asked for failed.
    init(_ error: any Error, during action: Action) {
        let error = CloudError.readable(error)
        if case CloudError.noAccount = error {
            self.init(text: String(localized: "PasteTron can't use iCloud"), steps: Self.steps(before: action))
        } else {
            self.init(text: error.localizedDescription)
        }
    }

    private static func steps(before action: Action) -> [String] {
        let lastStep =
            switch action {
            case .turnOn: String(localized: "Turn on PasteTron, then come back here and turn on sync.")
            case .delete: String(localized: "Turn on PasteTron, then come back here and delete the data again.")
            }
        return [
            String(localized: "Open System Settings and click your name. If you aren't signed in, sign in first."),
            String(localized: "Click iCloud, then click See All next to \"Saved to iCloud\"."),
            lastStep,
        ]
    }
}

struct SyncMessageView: View {
    let message: SyncMessage

    @State private var openingError: String?

    var body: some View {
        if message.steps.isEmpty {
            Text(message.text).foregroundStyle(.red)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(message.text).bold().foregroundStyle(.red)
                ForEach(Array(message.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(index + 1).").monospacedDigit()
                        Text(step)
                    }
                    .accessibilityElement(children: .combine)
                }
                Button("Open System Settings", action: openSystemSettings)
                if let openingError {
                    Text(openingError).foregroundStyle(.red)
                }
            }
        }
    }

    /// Opens only the app, because Apple documents no link to the iCloud settings.
    private func openSystemSettings() {
        openingError = nil
        Task {
            do {
                guard let url = SystemSettings.url else { throw CocoaError(.fileNoSuchFile) }
                try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
            } catch {
                openingError = error.localizedDescription
            }
        }
    }
}

enum SystemSettings {
    static var url: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences")
    }
}
