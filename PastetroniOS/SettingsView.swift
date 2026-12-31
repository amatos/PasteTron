import SwiftUI

struct SettingsView: View {
    let mirror: HistoryMirror
    let lock: AppLock

    @Environment(\.dismiss) private var dismiss
    @State private var isConfirming = false
    @State private var isDeleting = false
    @State private var errorMessage: String?
    @State private var lockError: String?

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
