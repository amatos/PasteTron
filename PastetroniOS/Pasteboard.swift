import UIKit
import UniformTypeIdentifiers

extension CapturedContent {
    func write(to pasteboard: UIPasteboard, options: [UIPasteboard.OptionsKey: Any]) {
        var item: [String: Any] = [:]
        if let image { item[image.type] = image.data }
        if !text.isEmpty { item[UTType.utf8PlainText.identifier] = text }
        if let url = urlString.flatMap(URL.init(string:)) { item[UTType.url.identifier] = url }
        if let rtf { item[UTType.rtf.identifier] = rtf }
        if let html { item[UTType.html.identifier] = html }
        pasteboard.setItems([item], options: options)
    }
}

extension HistoryMirror {
    /// Copies stay on this device unless the user chose otherwise. Through Universal Clipboard, a Mac could
    /// record them again as copies from another app.
    var copyOptions: [UIPasteboard.OptionsKey: Any] { [.localOnly: !sharesCopies] }
}

/// Reads what the user pastes, by the same rules as the Mac app.
extension CapturedContent {
    static let pastedTypes: [UTType] = [.utf8PlainText, .url, .rtf, .flatRTFD, .html] + imageTypes

    /// In order of preference. TIFF comes last because it is by far the largest.
    private static let imageTypes: [UTType] = [.gif, .jpeg, .heic, .png, .tiff]

    /// Returns nil if there is nothing but white space.
    init?(writtenText text: String) {
        guard text.contains(where: { !$0.isWhitespace }) else { return nil }
        self.init(text: text, urlString: Self.webLink(in: text))
    }

    init(pasting providers: [NSItemProvider]) async throws {
        guard let provider = providers.first else { throw EntryError.unreadable }
        if provider.isFile {
            // Otherwise the content of a text file would count as text, and the path of any file as a link.
            guard let image = await Self.image(in: provider) else { throw EntryError.file }
            self.init(image: image)
            guard size <= Self.maximumSize else { throw EntryError.tooLarge }
            return
        }
        let url = await provider.data(for: .url).flatMap {
            URL(dataRepresentation: $0, relativeTo: nil)?.absoluteString
        }
        let text = await provider.data(for: .utf8PlainText).map { String(decoding: $0, as: UTF8.self) } ?? ""
        self.init()
        // Copies such as spreadsheet cells also offer a picture of their text, so text comes first.
        // Browsers add the address of a copied image, which does not count as text.
        if text.isEmpty || text == url, let image = await Self.image(in: provider) {
            self.image = image
        } else {
            guard let text = text.isEmpty ? url : text else { throw EntryError.unreadable }
            self.text = text
            urlString = url ?? Self.webLink(in: text)
            rtf = await provider.data(for: .rtf)
            if rtf == nil { rtf = Self.rtf(fromRTFD: await provider.data(for: .flatRTFD)) }
            html = await provider.data(for: .html)
        }
        guard size <= Self.maximumSize else { throw EntryError.tooLarge }
    }

    private static func image(in provider: NSItemProvider) async -> CapturedImage? {
        for type in imageTypes {
            guard let data = await provider.data(for: type), let image = UIImage(data: data) else { continue }
            // PNG looks identical to TIFF and is several times smaller.
            if type == .tiff, let png = image.pngData() { return CapturedImage(data: png, type: UTType.png.identifier) }
            return CapturedImage(data: data, type: type.identifier)
        }
        return nil
    }

    /// RTFD is rich text with attachments. This keeps the text and its formatting only.
    private static func rtf(fromRTFD data: Data?) -> Data? {
        guard let data,
            let text = try? NSAttributedString(
                data: data, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil)
        else { return nil }
        return try? text.data(
            from: NSRange(location: 0, length: text.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }
}

extension NSItemProvider {
    /// Whether this is a file that the user copied, for example in the Files app.
    var isFile: Bool {
        hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
            || !registeredTypeIdentifiers(fileOptions: .openInPlace).isEmpty
    }

    fileprivate func data(for type: UTType) async -> Data? {
        guard hasItemConformingToTypeIdentifier(type.identifier) else { return nil }
        return await withCheckedContinuation { continuation in
            _ = loadDataRepresentation(for: type) { data, _ in continuation.resume(returning: data) }
        }
    }
}
