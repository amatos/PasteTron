import SwiftUI

/// The iCloud settings.
struct SyncSection: View {
    let settings: AppSettings
    let store: HistoryStore
    let sync: SyncController

    @State private var offer: SyncOffer?
    @State private var isTurningOff = false
    @State private var isDeleting = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        Section {
            if sync.isAvailable {
                Toggle("Sync history with iCloud", isOn: Binding(get: { sync.isOn }, set: setSync))
                    .disabled(isWorking)
                if isWorking {
                    ProgressView().controlSize(.small)
                } else if sync.isOn, !sync.isConnected, sync.message == nil {
                    Text("Sync starts when history is closed and iCloud can be reached.")
                        .foregroundStyle(.secondary)
                }
                if let message = errorMessage ?? sync.message {
                    Text(message).foregroundStyle(.red)
                }
                Button("Delete Data from iCloud…", role: .destructive) { isDeleting = true }
                    .disabled(isWorking)
            } else {
                Text("This copy of Pastetron was built without iCloud access.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("iCloud (Beta)")
        } footer: {
            Text("Keeps the same history on all your Macs. Removing an item also removes it from your other devices.")
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
        }
        .sheet(isPresented: Binding(get: { offer != nil }, set: { if !$0 { offer = nil } })) {
            if let offer {
                SyncOfferView(offer: offer, settings: settings, store: store, onConfirm: turnOn)
            }
        }
        .confirmationDialog("Turn off iCloud sync?", isPresented: $isTurningOff) {
            Button("Turn off iCloud sync, and keep iCloud data") { turnOff() }
            Button("Turn off iCloud sync, and remove iCloud data", role: .destructive, action: delete)
        } message: {
            Text(
                "This Mac keeps its history either way. Deleting it from iCloud also turns sync off on your other devices, which keep their own copies."
            )
        }
        .confirmationDialog("Delete your history from iCloud?", isPresented: $isDeleting) {
            Button("Delete from iCloud", role: .destructive, action: delete)
        } message: {
            Text(
                "This turns sync off on all your devices. Each one keeps its own copy of the history. You can't undo this."
            )
        }
    }

    private var isWorking: Bool { isLoading || sync.isBusy }

    private func setSync(_ isOn: Bool) {
        errorMessage = nil
        guard isOn else {
            isTurningOff = true
            return
        }
        run { offer = SyncOffer(local: settings.historyLimits, cloud: try await sync.cloudLimits()) }
    }

    private func turnOn(_ limits: HistoryLimits, recordsOtherDevices: Bool) {
        run {
            // This applies before anything can sync.
            let previous = settings.recordsOtherDevices
            settings.recordsOtherDevices = recordsOtherDevices
            do {
                try await sync.turnOn(limits: limits)
            } catch {
                if !sync.isOn { settings.recordsOtherDevices = previous }
                throw error
            }
        }
    }

    private func turnOff() {
        run { try sync.turnOff() }
    }

    private func delete() {
        run { try await sync.deleteFromCloud() }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        errorMessage = nil
        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                try await work()
            } catch {
                errorMessage = CloudError.readable(error).localizedDescription
            }
        }
    }
}

/// Explains what turning sync on changes, on this Mac and on the user's other devices.
private struct SyncOfferView: View {
    @State var offer: SyncOffer
    let settings: AppSettings
    let store: HistoryStore
    let onConfirm: (HistoryLimits, _ recordsOtherDevices: Bool) -> Void

    @State private var recordsOtherDevices = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section("Sync history with iCloud?") {
                    Text(
                        "Everything in your history is stored in your iCloud account and appears on all your Macs that sync. It counts toward your iCloud storage. This feature is in beta."
                    )
                }
                Section {
                    if let cloud = offer.cloud, cloud.days != offer.local.days {
                        Picker("Keep history for", selection: $offer.chosen.days) {
                            Text("\(Self.days(offer.local.days)) (this Mac)").tag(offer.local.days)
                            Text("\(Self.days(cloud.days)) (iCloud)").tag(cloud.days)
                        }
                    } else {
                        LabeledContent("Keep history for", value: Self.days(offer.chosen.days))
                    }
                    if let cloud = offer.cloud, cloud.size != offer.local.size {
                        Picker("Maximum total size", selection: $offer.chosen.size) {
                            Text("\(Self.size(offer.local.size)) (this Mac)").tag(offer.local.size)
                            Text("\(Self.size(cloud.size)) (iCloud)").tag(cloud.size)
                        }
                    } else {
                        LabeledContent("Maximum total size", value: Self.size(offer.chosen.size))
                    }
                } header: {
                    Text("Limits on all your devices")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if deletedItemCount > 0 {
                            Text("Items that will be deleted from this Mac: \(deletedItemCount).")
                        }
                        if offer.lowersCloudLimits {
                            Text("Your other devices will also delete items outside these limits.")
                        }
                        if offer.raisesCloudLimits {
                            Text("Your other devices will also keep more history than they do now.")
                        }
                        Text("If the combined history is too large, the oldest items are deleted everywhere.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                }
                Section {
                    Toggle("Record copies from other devices", isOn: $recordsOtherDevices)
                } header: {
                    Text("Universal Clipboard")
                } footer: {
                    Text(
                        "A copy from an app that you ignore on another Mac can reach this one through Universal Clipboard, and would then sync to all your devices. Leaving this off prevents that, but also skips what you copy on an iPhone or iPad."
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Turn On Sync") {
                    dismiss()
                    onConfirm(offer.chosen, recordsOtherDevices)
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var deletedItemCount: Int { store.items(outside: offer.chosen).count }

    private static func days(_ days: Int) -> String {
        days == AppSettings.defaultHistoryDays ? String(localized: "24 hours") : String(localized: "\(days) days")
    }

    private static func size(_ size: Int) -> String {
        Int64(size).formatted(.byteCount(style: .file))
    }
}
