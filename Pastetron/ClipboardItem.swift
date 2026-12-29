import Foundation
import SwiftData

/// One history entry. CloudKit needs every property to be optional or have a default value, and does
/// not support unique constraints. Once a version is released, properties can be added, but not removed,
/// renamed or changed between encrypted and not encrypted.
@Model
final class ClipboardItem {
    /// The same on all synced Macs, unlike the ID that SwiftData adds.
    var syncID: String?
    @Attribute(.allowsCloudEncryption) var text: String = ""
    @Attribute(.allowsCloudEncryption) var urlString: String?
    @Attribute(.externalStorage, .allowsCloudEncryption) var rtf: Data?
    @Attribute(.externalStorage, .allowsCloudEncryption) var html: Data?
    @Attribute(.externalStorage, .allowsCloudEncryption) var imageData: Data?
    @Attribute(.allowsCloudEncryption) var imageType: String?
    /// The size of the content in bytes.
    @Attribute(.allowsCloudEncryption) var size: Int = 0
    /// The bundle ID of the app that was in front when the copy was noticed.
    @Attribute(.allowsCloudEncryption) var sourceApp: String?
    @Attribute(.allowsCloudEncryption) var copiedAt: Date = Date.distantPast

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
