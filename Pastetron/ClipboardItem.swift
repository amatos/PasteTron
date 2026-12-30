import Foundation
import SwiftData

/// One history entry. New properties need a default value, so that existing history can still be opened.
/// `HistoryRecord` decides what is stored in iCloud.
@Model
final class ClipboardItem {
    /// The same on all synced Macs, and the name of the record in iCloud.
    var syncID: String?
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
    /// Whether iCloud does not have the latest change yet. It is saved together with the change, so that
    /// nothing is forgotten if Pastetron quits before the upload.
    var needsUpload: Bool = true
    /// Whether the record in iCloud has the content, which never changes and can be large.
    var isContentInCloud: Bool = false
    /// What CloudKit needs to know about the record to change it.
    var cloudRecord: Data?

    init(content: CapturedContent, sourceApp: String?, copiedAt: Date) {
        syncID = UUID().uuidString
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
