import Foundation
import SwiftData

/// Opens the history file. SwiftData stores history on this Mac only, `SyncedHistory` handles iCloud.
enum HistoryDatabase {
    static let fileName = "default.store"

    static func open(folder: URL = ModelConfiguration().url.deletingLastPathComponent()) throws -> ModelContainer {
        // Backups would keep items past the history limit. The folder setting also covers the -wal and -shm files.
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return try open(ModelConfiguration(url: folder.appending(path: fileName), cloudKitDatabase: .none))
    }

    /// Moves the history file and its parts into a new folder next to it, so that `open` starts empty.
    static func moveAside(folder: URL = ModelConfiguration().url.deletingLastPathComponent()) throws {
        // SwiftData keeps large data in a hidden folder named after the file.
        let dataFolder = ".\((fileName as NSString).deletingPathExtension)_SUPPORT"
        let destination = folder.appending(
            path: "Damaged History \(Date.now.formatted(.iso8601.timeSeparator(.omitted)))")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where url.lastPathComponent.hasPrefix(fileName) || url.lastPathComponent == dataFolder {
            try FileManager.default.moveItem(at: url, to: destination.appending(path: url.lastPathComponent))
        }
    }

    /// The system's reason why history can't be used, if it tells the user more than that. For most problems,
    /// such as a damaged file, the system only says that the file "couldn't be opened", even while saving.
    static func reason(for error: any Error) -> String? {
        let error = error as NSError
        let helpful: [CocoaError.Code] = [
            .fileReadNoPermission, .fileWriteNoPermission, .fileWriteOutOfSpace, .fileWriteVolumeReadOnly,
        ]
        guard error.domain == NSCocoaErrorDomain, helpful.contains(CocoaError.Code(rawValue: error.code)) else {
            return nil
        }
        return error.localizedDescription
    }

    static func open(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(
            for: ClipboardItem.self, ItemDeletion.self, SyncProgress.self, configurations: configuration)
    }
}
