import SwiftUI
import UniformTypeIdentifiers

/// Adds an entry by writing or pasting it.
struct AddEntryView: View {
    let mirror: HistoryMirror

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    /// Formatted text or an image, which can't be edited here.
    @State private var pasted: CapturedContent?
    @State private var image: UIImage?
    @State private var isWorking = false
    @State private var errorMessage: String?
    @FocusState private var isEditing: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let pasted {
                        preview(of: pasted)
                        Button("Clear", role: .destructive) { self.pasted = nil }
                    } else {
                        TextEditor(text: $text)
                            .frame(minHeight: 160)
                            .focused($isEditing)
                            .accessibilityLabel("Text of the entry")
                    }
                }
                Section {
                    // iOS draws this button itself, so it doesn't ask for permission each time.
                    PasteButton(supportedContentTypes: CapturedContent.pastedTypes) { paste($0) }
                    if isWorking { ProgressView() }
                    if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
                } footer: {
                    Text("The entry appears on all your devices.")
                }
            }
            .disabled(isWorking)
            .navigationTitle("Add Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add).disabled(content == nil || isWorking || !mirror.hasHistory)
                }
            }
            .onAppear { isEditing = true }
        }
    }

    private var content: CapturedContent? { pasted ?? CapturedContent(writtenText: text) }

    @ViewBuilder private func preview(of content: CapturedContent) -> some View {
        if content.image != nil {
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().background(Checkerboard())
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 240)
            .accessibilityElement()
            .accessibilityLabel("Image")
        } else {
            Text(content.text.prefix(1000)).lineLimit(12)
            if let url = content.urlString, url != content.text {
                Text(url).font(.footnote).foregroundStyle(.secondary)
            } else if content.rtf != nil || content.html != nil {
                Text("The formatting is kept.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func paste(_ providers: [NSItemProvider]) {
        run {
            let content = try await CapturedContent(pasting: providers)
            if let written = CapturedContent(writtenText: content.text), written == content {
                pasted = nil
                text = content.text
            } else {
                pasted = content
                image = nil
                if let data = content.image?.data {
                    image = await Thumbnail.make(from: data).map { UIImage(cgImage: $0.image) }
                }
            }
        }
    }

    private func add() {
        guard let content else { return }
        run {
            try await mirror.add(content)
            dismiss()
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        errorMessage = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await work()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
