import SwiftUI

struct SettingsView: View {
    let mirror: HistoryMirror

    @Environment(\.dismiss) private var dismiss
    @State private var isConfirming = false
    @State private var isDeleting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Delete Data from iCloud…", role: .destructive) { isConfirming = true }
                        .disabled(isDeleting)
                        .confirmationDialog(
                            "Delete your history from iCloud?", isPresented: $isConfirming, titleVisibility: .visible
                        ) {
                            Button("Delete from iCloud", role: .destructive, action: delete)
                        } message: {
                            Text(
                                "This turns sync off on all your devices. Macs keep their own copies of the history, while iPhones and iPads erase theirs. Entries that no Mac has fetched yet are lost. You can't undo this."
                            )
                        }
                    if isDeleting { ProgressView() }
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red)
                    } else if mirror.isDeletionPending, !isDeleting {
                        Text("The deletion is not complete yet. PasteTron finishes it as soon as it can reach iCloud while it is open.")
                    }
                } header: {
                    Text("iCloud")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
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
