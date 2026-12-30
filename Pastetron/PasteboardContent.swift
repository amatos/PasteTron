import AppKit
import ImageIO

/// Reads content from a pasteboard and writes it to one.
extension CapturedContent {
    /// Markers from nspasteboard.org that apps such as password managers put on sensitive copies.
    private static let skippedTypes: Set<NSPasteboard.PasteboardType> = [
        .init("org.nspasteboard.ConcealedType"),
        .init("org.nspasteboard.TransientType"),
    ]

    /// Image formats in order of preference. TIFF comes last because it is by far the largest, and
    /// because macOS also offers a TIFF version of other images.
    private static let imageTypes: [NSPasteboard.PasteboardType] = [
        .init("com.compuserve.gif"), .init("public.jpeg"), .init("public.heic"), .png, .tiff,
    ]

    /// Returns nil if the pasteboard holds nothing that should be recorded.
    init?(pasteboard: NSPasteboard) {
        let itemTypes = pasteboard.pasteboardItems?.flatMap(\.types) ?? []
        let types = Set(itemTypes + (pasteboard.types ?? []))
        guard types.isDisjoint(with: Self.skippedTypes) else { return nil }

        let url = pasteboard.string(forType: .URL)
        let text = pasteboard.string(forType: .string) ?? ""
        // Copies such as spreadsheet cells also offer a picture of their text, so text comes first.
        // Browsers add the address of a copied image, which does not count as text.
        if text.isEmpty || text == url, let image = Self.image(in: pasteboard) {
            self.image = image
        } else {
            // Copied files also offer their name as text, which is not what the user copied.
            guard !types.contains(.fileURL), let text = text.isEmpty ? url : text else { return nil }
            self.text = text
            urlString = url ?? Self.webLink(in: text)
            rtf = pasteboard.data(forType: .rtf) ?? Self.rtf(fromRTFD: pasteboard.data(forType: .rtfd))
            html = pasteboard.data(forType: .html)
        }
        guard size <= Self.maximumSize else { return nil }
    }

    func write(to pasteboard: NSPasteboard) {
        let item = NSPasteboardItem()
        if let image { item.setData(image.data, forType: .init(image.type)) }
        if !text.isEmpty { item.setString(text, forType: .string) }
        if let urlString { item.setString(urlString, forType: .URL) }
        if let rtf { item.setData(rtf, forType: .rtf) }
        if let html { item.setData(html, forType: .html) }
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }

    private static func image(in pasteboard: NSPasteboard) -> CapturedImage? {
        guard let type = pasteboard.availableType(from: imageTypes),
            let data = pasteboard.data(forType: type),
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetCount(source) > 0
        else { return nil }
        if type == .tiff, let png = png(from: source) {
            return CapturedImage(data: png, type: NSPasteboard.PasteboardType.png.rawValue)
        }
        return CapturedImage(data: data, type: type.rawValue)
    }

    /// PNG looks identical to TIFF and is several times smaller.
    private static func png(from source: CGImageSource) -> Data? {
        let data = NSMutableData()
        let type = NSPasteboard.PasteboardType.png.rawValue as CFString
        guard let destination = CGImageDestinationCreateWithData(data, type, 1, nil) else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, 0, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// RTFD is rich text with attachments. This keeps the text and its formatting only.
    private static func rtf(fromRTFD data: Data?) -> Data? {
        guard let data, let text = NSAttributedString(rtfd: data, documentAttributes: nil) else { return nil }
        return text.rtf(from: NSRange(location: 0, length: text.length))
    }
}
