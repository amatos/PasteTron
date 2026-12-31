import Foundation
import SwiftData

/// Opens the history file. SwiftData stores history on this Mac only, `SyncedHistory` handles iCloud.
enum HistoryDatabase {
    static func open(
        settings: AppSettings, folder: URL = ModelConfiguration().url.deletingLastPathComponent()
    ) throws -> ModelContainer {
        // Backups would keep items past the history limit. The folder setting also covers the -wal and -shm files.
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return try open(ModelConfiguration(url: folder.appending(path: settings.historyFile), cloudKitDatabase: .none))
    }

    static func open(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(
            for: ClipboardItem.self, ItemDeletion.self, SyncProgress.self, configurations: configuration)
    }
}
