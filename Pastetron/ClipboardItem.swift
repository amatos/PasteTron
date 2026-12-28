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
    var copiedAt: Date = Date.distantPast

    init(content: CapturedContent, copiedAt: Date) {
        text = content.text
        urlString = content.urlString
        rtf = content.rtf
        html = content.html
        self.copiedAt = copiedAt
    }

    var content: CapturedContent {
        CapturedContent(text: text, urlString: urlString, rtf: rtf, html: html)
    }
}
