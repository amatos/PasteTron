import Foundation
import SwiftData

/// One history entry. CloudKit needs every property to be optional or have a default value, and does
/// not support unique constraints.
@Model
final class ClipboardItem {
    var text: String = ""
    var urlString: String?
    @Attribute(.externalStorage) var rtf: Data?
    @Attribute(.externalStorage) var html: Data?
    @Attribute(.externalStorage) var imageData: Data?
    var imageType: String?
    /// The size of the content in bytes.
    var size: Int = 0
    /// The bundle ID of the app that was in front when the copy was noticed.
    var sourceApp: String?
    var copiedAt: Date = Date.distantPast

    init(content: CapturedContent, sourceApp: String?, copiedAt: Date) {
        text = content.text
        urlString = content.urlString
        rtf = content.rtf
        html = content.html
        imageData = content.image?.data
        imageType = content.image?.type
        size = content.size
        self.sourceApp = sourceApp
        self.copiedAt = copiedAt
    }

    var content: CapturedContent {
        var image: CapturedImage?
        if let imageData, let imageType { image = CapturedImage(data: imageData, type: imageType) }
        return CapturedContent(text: text, urlString: urlString, rtf: rtf, html: html, image: image)
    }

    var typeName: String {
        if imageType != nil { return String(localized: "Image") }
        if urlString != nil { return String(localized: "Link") }
        return rtf != nil || html != nil ? String(localized: "Rich Text") : String(localized: "Text")
    }
}
