import SwiftData
import SwiftUI

struct HistoryView: View {
    let mirror: HistoryMirror

    var body: some View {
        NavigationStack {
            HistoryList(mirror: mirror)
                .navigationTitle("PasteTron")
                .navigationBarTitleDisplayMode(.inline)
        }
        .modelContainer(mirror.container)
    }
}

private struct HistoryList: View {
    let mirror: HistoryMirror

    @Query(sort: \ClipboardItem.copiedAt, order: .reverse) private var items: [ClipboardItem]

    var body: some View {
        List {
            if !items.isEmpty, let problem = mirror.status.problem {
                Label(problem, systemImage: "exclamationmark.icloud")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            ForEach(items) { item in
                HistoryRow(item: item).listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .overlay { if items.isEmpty { EmptyHistoryView(status: mirror.status) } }
        .refreshable { await mirror.refresh() }
    }
}

extension HistoryMirror.Status {
    /// Why the items on this device may be out of date.
    var problem: String? {
        switch self {
        case .noConnection: String(localized: "Can't reach iCloud. This is the history stored on this device.")
        case .failed(let reason): reason
        case .loading, .upToDate, .noAccount, .syncOff: nil
        }
    }
}

/// Explains why there is nothing to show.
struct EmptyHistoryView: View {
    let status: HistoryMirror.Status

    var body: some View {
        switch status {
        case .loading:
            ProgressView("Loading history…")
        case .upToDate:
            ContentUnavailableView(
                "No Clipboard Items", systemImage: "clipboard",
                description: Text("What you copy on your Macs appears here."))
        case .noAccount:
            ContentUnavailableView(
                "No Access to iCloud", systemImage: "icloud.slash",
                description: Text(
                    "In the Settings app, check that you are signed in to iCloud, and that iCloud is turned on for PasteTron."))
        case .syncOff:
            ContentUnavailableView(
                "Sync Is Off", systemImage: "arrow.triangle.2.circlepath",
                description: Text(
                    "None of your Macs syncs its history. Turn on iCloud sync in the settings of PasteTron on a Mac that uses the same iCloud account."))
        case .noConnection:
            ContentUnavailableView(
                "No Connection", systemImage: "wifi.slash",
                description: Text("Your history appears here as soon as PasteTron can reach iCloud."))
        case .failed(let reason):
            ContentUnavailableView(
                "Can't Load History", systemImage: "exclamationmark.icloud", description: Text(reason))
        }
    }
}
