import Foundation
import SwiftData

/// How far this device has followed the history in iCloud. It is stored next to the items, so that both
/// always match, and exists only once the user agreed to store a copy on this device.
@Model
final class MirrorProgress {
    /// The iCloud account that the items belong to.
    var account: String?
    var historyID: UUID?
    var changeToken: Data?
    var days: Int?
    var size: Int?
    /// The history ID that this device wrote to iCloud to delete the history there, until everything is
    /// deleted. If iCloud has another one, it never accepted the deletion, or something newer replaced it.
    var deletionID: UUID?
    /// How many entries were erased before they were sent, until the user has seen it.
    var lostEntryCount: Int = 0
    /// Whether the user turned the app lock on.
    var isLockOn: Bool = false
    /// Whether copies made in this app can reach other devices through Universal Clipboard.
    var sharesCopies: Bool = false

    init() {}

    /// The limits that the Macs share, as last seen.
    var limits: HistoryLimits? {
        get {
            guard let days, let size else { return nil }
            return HistoryLimits(days: days, size: size)
        }
        set {
            days = newValue?.days
            size = newValue?.size
        }
    }
}

/// The file with this device's copy of the history.
enum MirrorDatabase {
    static let folder = URL.applicationSupportDirectory.appending(path: "History")

    /// Fails while the device is locked, because the file can't be read then.
    static func open(in folder: URL = folder) throws -> ModelContainer {
        var folder = folder
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let container = try open(
            ModelConfiguration(url: folder.appending(path: "History.store"), cloudKitDatabase: .none))
        try protectFiles(in: folder)
        return container
    }

    static func open(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(
            for: ClipboardItem.self, ItemDeletion.self, MirrorProgress.self, configurations: configuration)
    }

    /// New files get the protection of their folder, except for the `-shm` file, which SQLite creates with a
    /// weaker one.
    private static func protectFiles(in folder: URL) throws {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        for case let file as URL in files ?? .init() {
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete], ofItemAtPath: file.path)
        }
    }
}
