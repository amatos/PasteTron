import SwiftData
import SwiftUI

/// The history list, shared by the side panel and the window.
struct HistoryView: View {
    let monitor: ClipboardMonitor
    let store: HistoryStore
    let onChoose: () -> Void

    @Query(sort: \ClipboardItem.copiedAt, order: .reverse) private var items: [ClipboardItem]
    @State private var selection: ClipboardItem.ID?
    @FocusState private var isListFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ClipboardAccessNotice(access: monitor.access)

            List(items, selection: $selection) { item in
                HistoryRow(item: item)
            }
            .scrollContentBackground(.hidden)
            .focused($isListFocused)
            .contextMenu(forSelectionType: ClipboardItem.ID.self) { ids in
                if let item = item(in: ids) {
                    Button("Copy") { choose(item) }
                    Button("Remove", role: .destructive) { remove(item) }
                }
            } primaryAction: { ids in
                if let item = item(in: ids) { choose(item) }
            }
            .onDeleteCommand {
                if let selection, let item = item(in: [selection]) { remove(item) }
            }
            .overlay {
                if items.isEmpty {
                    ContentUnavailableView("No Clipboard Items", systemImage: "clipboard")
                }
            }
        }
        .onAppear {
            selection = items.first?.id
        }
        .task { await focusList() }
    }

    /// SwiftUI ignores focus requests until the list is on screen, and does not say when that is.
    private func focusList() async {
        for _ in 0..<20 where !isListFocused && !Task.isCancelled {
            isListFocused = true
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func item(in ids: Set<ClipboardItem.ID>) -> ClipboardItem? {
        items.first { ids.contains($0.id) }
    }

    private func choose(_ item: ClipboardItem) {
        monitor.copy(item)
        onChoose()
    }

    private func remove(_ item: ClipboardItem) {
        if selection == item.id, let index = items.firstIndex(of: item) {
            // Keep a selection, so Delete can be pressed again.
            let neighbor = index + 1 < items.count ? index + 1 : index - 1
            selection = items.indices.contains(neighbor) ? items[neighbor].id : nil
        }
        store.remove(item)
    }
}

private struct HistoryRow: View {
    let item: ClipboardItem
    @State private var formattedText: AttributedString?

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                // A copy can be megabytes long, so only the visible start is laid out.
                Text(formattedText ?? AttributedString(plainText))
                    .lineLimit(3)
                Text(item.copiedAt, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol)
        }
        .padding(.vertical, 4)
        // Reading HTML can run other work on the main thread, which is unsafe while a view is drawn.
        .task { formattedText = FormattedPreview.make(rtf: item.rtf, html: item.html) }
    }

    private var plainText: String {
        item.text.prefix(FormattedPreview.maximumLength).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var symbol: String {
        if item.urlString != nil { return "link" }
        return item.rtf != nil || item.html != nil ? "textformat" : "text.alignleft"
    }
}
