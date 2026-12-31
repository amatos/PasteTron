import Foundation
import SwiftData

/// Opens the history file. SwiftData stores history on this Mac only, `SyncedHistory` handles iCloud.
enum HistoryDatabase {
    static func open(
        settings: AppSettings, folder: URL = ModelConfiguration().url.deletingLastPathComponent()
    ) throws -> ModelContainer {
        try open(ModelConfiguration(url: folder.appending(path: settings.historyFile), cloudKitDatabase: .none))
    }

    /// Moves the history file and its parts into a new folder next to it, so that `open` starts empty.
    static func moveAside(
        settings: AppSettings, folder: URL = ModelConfiguration().url.deletingLastPathComponent()
    ) throws {
        let name = settings.historyFile
        // SwiftData keeps large data in a hidden folder named after the file.
        let dataFolder = ".\((name as NSString).deletingPathExtension)_SUPPORT"
        let destination = folder.appending(
            path: "Damaged History \(Date.now.formatted(.iso8601.timeSeparator(.omitted)))")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where url.lastPathComponent.hasPrefix(name) || url.lastPathComponent == dataFolder {
            try FileManager.default.moveItem(at: url, to: destination.appending(path: url.lastPathComponent))
        }
    }

    static func open(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(
            for: ClipboardItem.self, ItemDeletion.self, SyncProgress.self, configurations: configuration)
    }
}
