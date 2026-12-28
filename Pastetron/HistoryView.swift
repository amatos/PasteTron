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
                HistoryRow(item: item, isSelected: item.id == selection, isListFocused: isListFocused)
                    .background(SystemHighlightRemover())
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
    let isSelected: Bool
    let isListFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .frame(width: 18)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                if item.imageType != nil {
                    ImagePreview(item: item)
                } else {
                    TextPreview(item: item)
                }
                Text(item.copiedAt, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .foregroundStyle(isHighlighted ? Color.white : .primary)
            .background(highlight, in: .rect(cornerRadius: 8))
        }
    }

    private var isHighlighted: Bool { isSelected && isListFocused }

    private var highlight: Color {
        guard isSelected else { return .clear }
        return Color(
            nsColor: isListFocused ? .selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor)
    }

    private var symbol: String {
        if item.imageType != nil { return "photo" }
        if item.urlString != nil { return "link" }
        return item.rtf != nil || item.html != nil ? "textformat" : "text.alignleft"
    }
}

/// Turns off the list's own highlight, which covers the whole row including the icon. SwiftUI has no
/// setting for this, so it is changed on the AppKit table behind the list.
private struct SystemHighlightRemover: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { FinderView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class FinderView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            var ancestor = superview
            while let view = ancestor, !(view is NSTableView) { ancestor = view.superview }
            (ancestor as? NSTableView)?.selectionHighlightStyle = .none
        }
    }
}

private struct TextPreview: View {
    let item: ClipboardItem
    @State private var formattedText: AttributedString?

    var body: some View {
        Text(formattedText ?? AttributedString(plainText))
            .lineLimit(3)
            // Reading HTML can run other work on the main thread, which is unsafe while a view is drawn.
            .task { formattedText = FormattedPreview.make(rtf: item.rtf, html: item.html) }
    }

    /// A copy can be megabytes long, so only the visible start is laid out.
    private var plainText: String {
        item.text.prefix(FormattedPreview.maximumLength).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct ImagePreview: View {
    let item: ClipboardItem
    @State private var thumbnail: Thumbnail?

    private static let height: CGFloat = 80

    var body: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail.image, scale: 2)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 4))
                    .frame(maxWidth: min(CGFloat(thumbnail.width), 240), maxHeight: Self.height, alignment: .topLeading)
                    .accessibilityElement()
                    .accessibilityLabel("Image, \(thumbnail.width) by \(thumbnail.height) pixels")
            } else {
                Text("Image")
            }
        }
        // The height is fixed so that rows don't jump when their thumbnail appears.
        .frame(height: Self.height, alignment: .topLeading)
        .task {
            if let data = item.imageData { thumbnail = await Thumbnail.make(from: data) }
        }
    }
}
