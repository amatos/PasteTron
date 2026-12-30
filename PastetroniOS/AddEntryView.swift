import SwiftUI
import UniformTypeIdentifiers

/// Adds an entry by writing or pasting it.
struct AddEntryView: View {
    let mirror: HistoryMirror
    @Bindable var draft: EntryDraft

    @State private var image: UIImage?
    @State private var isWorking = false
    @State private var errorMessage: String?
    @FocusState private var isEditing: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let pasted = draft.pasted {
                        preview(of: pasted)
                        Button("Clear", role: .destructive) { draft.pasted = nil }
                    } else {
                        TextEditor(text: $draft.text)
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
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { draft.isOpen = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add).disabled(draft.content == nil || isWorking || !mirror.hasHistory)
                }
            }
            .onAppear { isEditing = true }
            .task { await loadImage() }
        }
    }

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
            draft.paste(try await CapturedContent(pasting: providers))
            image = nil
            await loadImage()
        }
    }

    private func loadImage() async {
        guard let data = draft.pasted?.image?.data else { return }
        image = await Thumbnail.make(from: data).map { UIImage(cgImage: $0.image) }
    }

    private func add() {
        guard let content = draft.content else { return }
        run {
            try await mirror.add(content)
            // This view can be gone, if the app was locked in the meantime.
            draft.isOpen = false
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
