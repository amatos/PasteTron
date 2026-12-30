import UIKit
import UniformTypeIdentifiers

extension CapturedContent {
    /// Stays on this device. Through Universal Clipboard, a Mac could record it again as a copy from
    /// another app.
    func write(to pasteboard: UIPasteboard) {
        var item: [String: Any] = [:]
        if let image { item[image.type] = image.data }
        if !text.isEmpty { item[UTType.utf8PlainText.identifier] = text }
        if let url = urlString.flatMap(URL.init(string:)) { item[UTType.url.identifier] = url }
        if let rtf { item[UTType.rtf.identifier] = rtf }
        if let html { item[UTType.html.identifier] = html }
        pasteboard.setItems([item], options: [.localOnly: true])
    }
}
