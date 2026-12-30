import Foundation

/// Clipboard content. It is either text or an image.
struct CapturedContent: Equatable {
    var text = ""
    var urlString: String?
    var rtf: Data?
    var html: Data?
    var image: CapturedImage?
}

struct CapturedImage: Equatable {
    var data: Data
    /// The uniform type identifier of the image format, such as `public.png`.
    var type: String
}

extension CapturedContent {
    /// Larger copies are not recorded.
    static let maximumSize = 50_000_000

    /// The size in bytes.
    nonisolated var size: Int {
        text.utf8.count + (rtf?.count ?? 0) + (html?.count ?? 0) + (image?.data.count ?? 0)
    }

    /// The text as a web link, if the whole text is one.
    static func webLink(in text: String) -> String? {
        guard text.utf8.count <= 8192 else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace),
            let url = URL(string: trimmed),
            ["http", "https"].contains(url.scheme?.lowercased()),
            url.host() != nil
        else { return nil }
        return trimmed
    }
}
