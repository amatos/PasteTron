import SwiftUI

struct SettingsView: View {
    let mirror: HistoryMirror
    let lock: AppLock

    @Environment(\.dismiss) private var dismiss
    @State private var isConfirming = false
    @State private var isDeleting = false
    @State private var errorMessage: String?
    @State private var lockError: String?
    @State private var sharingError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let method = lock.method {
                        Toggle(method.lockTitle, isOn: Binding(get: { mirror.isLockOn }, set: setLock))
                    }
                    if let message = lockError ?? lock.errorMessage { Text(message).foregroundStyle(.red) }
                } footer: {
                    Text("PasteTron locks as soon as you leave it. You can always unlock it with the device passcode.")
                }
                Section {
                    Toggle(
                        "Share Copies with Other Devices",
                        isOn: Binding(get: { mirror.sharesCopies }, set: setSharesCopies))
                    if let sharingError { Text(sharingError).foregroundStyle(.red) }
                } header: {
                    Text("Universal Clipboard")
                } footer: {
                    Text(
                        "What you copy in PasteTron can then be pasted on your other devices. If a Mac has “Record copies from other devices” turned on, it can record the copy again. The item then moves to the top on all devices, and shows the app that was in front on that Mac as its source. To prevent this, turn that setting off on the Mac."
                    )
                }
                Section {
                    Button("Delete Data from iCloud…", role: .destructive) { isConfirming = true }
                        .disabled(isDeleting)
                        .confirmationDialog(
                            "Delete your history from iCloud?", isPresented: $isConfirming, titleVisibility: .visible
                        ) {
                            Button("Delete from iCloud", role: .destructive, action: delete)
                        } message: {
                            Text(
                                "This turns sync off on all your devices. Mac computers keep their own copies of the history, while iPhone and iPad devices erase theirs. Entries that no Mac has fetched yet are lost. You can't undo this."
                            )
                        }
                    if isDeleting { ProgressView() }
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red)
                    } else if mirror.isDeletionPending, !isDeleting {
                        Text(
                            "The deletion is not complete yet. PasteTron finishes it as soon as it can reach iCloud while it is open."
                        )
                    }
                } header: {
                    Text("iCloud")
                }
                Section {
                    NavigationLink("About PasteTron") { AboutView() }
                    NavigationLink("Privacy Policy") {
                        PrivacyPolicyView()
                            .navigationTitle("Privacy Policy")
                            .navigationBarTitleDisplayMode(.inline)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func setLock(_ isOn: Bool) {
        lockError = nil
        Task {
            do {
                if isOn { try lock.turnOn() } else { try await lock.turnOff() }
            } catch {
                lockError = error.localizedDescription
            }
        }
    }

    private func setSharesCopies(_ isOn: Bool) {
        sharingError = nil
        do {
            try mirror.setSharesCopies(isOn)
        } catch {
            sharingError = error.localizedDescription
        }
    }

    private func delete() {
        errorMessage = nil
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                try await mirror.deleteFromCloud()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
