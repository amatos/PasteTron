import SwiftUI
import UniformTypeIdentifiers

/// A text field that also accepts images, from its menu, the keyboard and its suggestions. `TextEditor`
/// ignores them.
struct EntryTextEditor: UIViewRepresentable {
    @Binding var text: String
    /// Receives what doesn't belong in the text.
    let onPaste: ([NSItemProvider]) -> Void

    func makeUIView(context: Context) -> EntryTextView {
        let view = EntryTextView()
        view.delegate = context.coordinator
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.accessibilityLabel = String(localized: "Text of the entry")
        return view
    }

    func updateUIView(_ view: EntryTextView, context: Context) {
        context.coordinator.editor = self
        view.onPaste = onPaste
        view.isEditable = context.environment.isEnabled
        if view.text != text { view.text = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(editor: self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var editor: EntryTextEditor

        init(editor: EntryTextEditor) { self.editor = editor }

        func textViewDidChange(_ view: UITextView) { editor.text = view.text }
    }
}

final class EntryTextView: UITextView {
    var onPaste: ([NSItemProvider]) -> Void = { _ in }
    var pasteboard = UIPasteboard.general

    init() {
        super.init(frame: .zero, textContainer: nil)
        // The keyboard only suggests what the view accepts.
        pasteConfiguration = UIPasteConfiguration(
            acceptableTypeIdentifiers: CapturedContent.pastedTypes.map(\.identifier))
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { becomeFirstResponder() }
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), isEditable, !pasteboard.itemProviders.belongInText { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        let providers = pasteboard.itemProviders
        if providers.belongInText { super.paste(sender) } else { onPaste(providers) }
    }

    override func canPaste(_ itemProviders: [NSItemProvider]) -> Bool {
        !itemProviders.belongInText || super.canPaste(itemProviders)
    }

    override func paste(itemProviders: [NSItemProvider]) {
        if itemProviders.belongInText { super.paste(itemProviders: itemProviders) } else { onPaste(itemProviders) }
    }
}

extension [NSItemProvider] {
    /// Whether the text view can insert this itself. It can't insert images, and files are refused.
    fileprivate var belongInText: Bool {
        guard let first else { return true }
        if first.isFile { return false }
        return first.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
            || !first.hasItemConformingToTypeIdentifier(UTType.image.identifier)
    }
}
