import AppKit
import SwiftUI

/// The search field above the history list. SwiftUI's own text field takes the focus some time after it
/// is asked to, and selects its text then. Letters typed in the meantime were lost. The AppKit field
/// takes the focus at once.
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    /// Lets the list move the focus to the field.
    let focus: SearchFieldFocus
    let onMove: (_ offset: Int) -> Void
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = String(localized: "Search")
        field.controlSize = .large
        field.delegate = context.coordinator
        focus.field = field
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: SearchField

        init(_ parent: SearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp): parent.onMove(-1)
            case #selector(NSResponder.moveDown): parent.onMove(1)
            case #selector(NSResponder.insertNewline): parent.onSubmit()
            // A search field would only clear its text. Esc closes history wherever the focus is.
            case #selector(NSResponder.cancelOperation): control.window?.cancelOperation(nil)
            default: return false
            }
            return true
        }
    }
}

/// Moves the focus to the search field.
final class SearchFieldFocus {
    fileprivate weak var field: NSSearchField?
    /// Whether the user went to the field, so that opening history no longer focuses the list.
    var wasRequested = false
    var window: NSWindow? { field?.window }

    func request() {
        wasRequested = true
        field?.window?.makeFirstResponder(field)
    }

    /// Returns false if the field doesn't have the focus, or has no typing to undo.
    func undoTyping() -> Bool {
        guard let undoManager = field?.currentEditor()?.undoManager, undoManager.canUndo else { return false }
        undoManager.undo()
        return true
    }

    /// Continues in the field with text that was typed elsewhere.
    func request(typing text: String) {
        request()
        guard let editor = field?.currentEditor() as? NSTextView else { return }
        // The field selects its text when it gets the focus, and typing would replace it.
        editor.moveToEndOfDocument(nil)
        editor.insertText(text, replacementRange: editor.selectedRange())
    }
}
