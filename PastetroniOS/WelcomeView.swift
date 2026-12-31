import SwiftUI

/// The first-run explanation. Nothing is downloaded before the user agrees.
struct WelcomeView: View {
    let mirror: HistoryMirror
    let lock: AppLock

    @State private var error: String?
    @State private var isLockOn = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // The space that doesn't break keeps "Welcome to" on one line if large text needs two.
                Text("Welcome\u{00A0}to PasteTron")
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                point(
                    "PasteTron shows the clipboard history that your Mac computers sync through iCloud. It doesn't automatically capture history on this device, but you can type or paste items that are then added to the synced history.",
                    systemImage: "macbook.and.iphone")
                point(
                    "To be fast and to work offline, it stores a copy of that history on this device. The copy can't be read while the device is locked, and is left out of device backups.",
                    systemImage: "lock")
                point(
                    "If the history is deleted from iCloud, or PasteTron can't use iCloud any more, the copy is erased.",
                    systemImage: "trash")
                if let method = lock.method {
                    Toggle(isOn: $isLockOn) {
                        Text(method.lockTitle)
                        Text(
                            "Locks PasteTron as soon as you leave it. You can change this later in its settings. Either way, you confirm once that it's you before your history is downloaded."
                        )
                    }
                }
            }
            .frame(maxWidth: 560)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            VStack {
                if let error = error ?? lock.errorMessage { Text(error).foregroundStyle(.red) }
                Button(action: start) {
                    Text("Download History").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: 560)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }

    private func point(_ text: LocalizedStringKey, systemImage: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(.tint)
                .frame(minWidth: 32)
                .accessibilityHidden(true)
            Text(text)
        }
    }

    private func start() {
        error = nil
        Task {
            do {
                try await lock.startMirror(withLock: isLockOn)
                await mirror.refresh()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
