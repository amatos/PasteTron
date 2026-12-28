import SwiftData
import SwiftUI

/// The history list, shared by the side panel and the window.
struct HistoryView: View {
    let monitor: ClipboardMonitor
    let store: HistoryStore
    let onChoose: () -> Void

    @Query(sort: \ClipboardItem.copiedAt, order: .reverse) private var items: [ClipboardItem]
    @State private var selection: ClipboardItem.ID?
    @State private var isCommandHeld = false
    @FocusState private var isListFocused: Bool

    /// How many items have a Command-number shortcut: 1 to 9, then 0.
    private static let shortcutCount = 10

    var body: some View {
        VStack(spacing: 0) {
            ClipboardAccessNotice(access: monitor.access)

            List(items, selection: $selection) { item in
                HistoryRow(
                    item: item, isSelected: item.id == selection, isListFocused: isListFocused,
                    shortcutDigit: isCommandHeld ? shortcutDigit(of: item) : nil
                )
                .listRowSeparator(.hidden)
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
        .background { numberShortcuts }
        .onModifierKeysChanged(mask: .command) { _, keys in
            isCommandHeld = keys.contains(.command)
        }
        .onAppear {
            selection = items.first?.id
        }
        .task { await focusList() }
    }

    private var numberShortcuts: some View {
        ForEach(0..<Self.shortcutCount, id: \.self) { index in
            Button("Copy item \(index + 1)") {
                if items.indices.contains(index) { choose(items[index]) }
            }
            .keyboardShortcut(KeyEquivalent(Character("\(Self.digit(at: index))")), modifiers: .command)
        }
        .hidden()
    }

    private func shortcutDigit(of item: ClipboardItem) -> Int? {
        items.prefix(Self.shortcutCount).firstIndex(of: item).map(Self.digit)
    }

    private static func digit(at index: Int) -> Int { (index + 1) % 10 }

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
    /// The digit that copies this item, while the Command key is held.
    let shortcutDigit: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if item.imageType != nil {
                ImagePreview(item: item)
            } else {
                TextPreview(item: item)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.opacity(0.5))
        .clipShape(.rect(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(borderColor, lineWidth: isSelected ? 3 : 1)
        }
    }

    private var header: some View {
        let app = item.sourceApp.flatMap(SourceApp.find)
        let background = app?.color ?? .neutral
        return HStack(spacing: 6) {
            Text(typeName).fontWeight(.semibold)
            Text(item.copiedAt, format: .relative(presentation: .named))
            Spacer(minLength: 0)
            if let shortcutDigit {
                Text(verbatim: "⌘\(shortcutDigit)")
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            if let app {
                Image(nsImage: app.icon)
                    .resizable()
                    .frame(width: 18, height: 18)
                    .accessibilityLabel("From \(app.name)")
            }
        }
        .font(.caption)
        .lineLimit(1)
        .foregroundStyle(background.textColor)
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(background.color)
    }

    private var borderColor: Color {
        guard isSelected else { return Color(nsColor: .separatorColor) }
        return isListFocused ? .accentColor : .secondary
    }

    private var typeName: LocalizedStringKey {
        if item.imageType != nil { return "Image" }
        if item.urlString != nil { return "Link" }
        return item.rtf != nil || item.html != nil ? "Rich Text" : "Text"
    }
}

/// Turns off the list's own highlight, which would fill the row behind its border. SwiftUI has no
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

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let thumbnail {
                    Image(decorative: thumbnail.image, scale: 2)
                        .resizable()
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: 4))
                        .frame(maxWidth: min(CGFloat(thumbnail.width), 240))
                        .accessibilityElement()
                        .accessibilityLabel("Image, \(thumbnail.width) by \(thumbnail.height) pixels")
                } else {
                    Color.clear
                }
            }
            // The heights are fixed so that rows don't jump when their thumbnail appears.
            .frame(height: 80)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(Checkerboard())
            Text(verbatim: thumbnail.map { "\($0.width) × \($0.height)" } ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(height: 18)
                .accessibilityHidden(true)
        }
        .task {
            if let data = item.imageData { thumbnail = await Thumbnail.make(from: data) }
        }
    }
}

/// Makes the transparent areas of an image visible.
private struct Checkerboard: View {
    @Environment(\.colorScheme) private var colorScheme

    private static let squareSize: CGFloat = 6

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: colorScheme == .dark ? 0.3 : 1)))
            var squares = Path()
            for row in 0..<Int((size.height / Self.squareSize).rounded(.up)) {
                for column in stride(from: row % 2, to: Int((size.width / Self.squareSize).rounded(.up)), by: 2) {
                    squares.addRect(
                        CGRect(
                            x: CGFloat(column) * Self.squareSize, y: CGFloat(row) * Self.squareSize,
                            width: Self.squareSize, height: Self.squareSize))
                }
            }
            context.fill(squares, with: .color(Color(white: colorScheme == .dark ? 0.2 : 0.85)))
        }
    }
}
