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
    var copiedAt: Date = Date.distantPast

    init(content: CapturedContent, copiedAt: Date) {
        text = content.text
        urlString = content.urlString
        rtf = content.rtf
        html = content.html
        imageData = content.image?.data
        imageType = content.image?.type
        self.copiedAt = copiedAt
    }

    var content: CapturedContent {
        var image: CapturedImage?
        if let imageData, let imageType { image = CapturedImage(data: imageData, type: imageType) }
        return CapturedContent(text: text, urlString: urlString, rtf: rtf, html: html, image: image)
    }
}
