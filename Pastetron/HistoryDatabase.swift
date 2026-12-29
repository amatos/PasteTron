import CoreData
import Observation
import SwiftData
import os

/// The history file, which syncs through iCloud only while it is open for syncing.
@Observable
final class HistoryDatabase {
    enum SyncEvent {
        case imported
        case failed(any Error)
        case finished
    }

    private(set) var container: ModelContainer
    private(set) var isSyncing = false
    /// True while history is being sent or fetched.
    var isTransferring: Bool { !transfers.isEmpty }

    /// What happens after the database was replaced or opened differently. Items read before are invalid.
    @ObservationIgnored var onReopen: (ModelContext) -> Void = { _ in }
    @ObservationIgnored var onSyncEvent: (SyncEvent) -> Void = { _ in }

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let cloudContainer: String?
    @ObservationIgnored private var transfers: Set<UUID> = []
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    @ObservationIgnored private let logger = Logger(subsystem: "Pastetron", category: "database")

    private var url: URL { folder.appending(path: settings.historyFile) }

    /// Opens history without syncing.
    init(
        settings: AppSettings,
        folder: URL = ModelConfiguration().url.deletingLastPathComponent(),
        cloudContainer: String? = nil
    ) throws {
        self.settings = settings
        self.folder = folder
        self.cloudContainer = cloudContainer
        container = try Self.container(at: folder.appending(path: settings.historyFile))
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
            guard let event = notification.userInfo?[key] as? NSPersistentCloudKitContainer.Event
            else { return }
            let id = event.identifier
            guard event.endDate != nil else {
                MainActor.assumeIsolated { _ = self?.transfers.insert(id) }
                return
            }
            let result: SyncEvent =
                if let error = event.error { .failed(error) } else if event.type == .import { .imported } else { .finished }
            MainActor.assumeIsolated {
                self?.transfers.remove(id)
                self?.report(result)
            }
        }
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func setSyncing(_ syncs: Bool) throws {
        guard syncs != isSyncing else { return }
        container = try Self.container(at: url, cloudContainer: syncs ? cloudContainer : nil)
        isSyncing = syncs
        transfers = []
        onReopen(container.mainContext)
    }

    /// Moves history to a new file that iCloud knows nothing about. Without this, everything deleted
    /// while sync was off would also be deleted from the other Macs when sync is turned on again.
    func startOver() throws {
        let oldFile = settings.historyFile
        let newFile = "history-\(UUID().uuidString).store"
        let newContainer: ModelContainer
        do {
            newContainer = try Self.container(at: folder.appending(path: newFile))
            try copyItems(to: newContainer)
        } catch {
            deleteFiles(of: newFile)
            throw error
        }
        settings.historyFile = newFile
        container = newContainer
        isSyncing = false
        onReopen(container.mainContext)
        deleteFiles(of: oldFile)
    }

    private func copyItems(to newContainer: ModelContainer) throws {
        let ids = try ModelContext(container).fetchIdentifiers(FetchDescriptor<ClipboardItem>())
        // Images can add up to gigabytes, so only a few items are in memory at a time.
        for start in stride(from: 0, to: ids.count, by: 20) {
            try autoreleasepool {
                let source = ModelContext(container)
                let target = ModelContext(newContainer)
                for id in ids[start..<min(start + 20, ids.count)] {
                    guard let item = source.model(for: id) as? ClipboardItem else { continue }
                    target.insert(ClipboardItem(content: item.content, sourceApp: item.sourceApp, copiedAt: item.copiedAt))
                }
                try target.save()
            }
        }
    }

    /// SQLite and SwiftData keep several files and folders next to the main one.
    private func deleteFiles(of file: String) {
        let name = file.replacing(".store", with: "")
        let related = [file, "\(file)-wal", "\(file)-shm", ".\(name)_SUPPORT", "\(name)_ckAssets"]
        for path in related.map({ folder.appending(path: $0) }) where FileManager.default.fileExists(atPath: path.path) {
            do {
                try FileManager.default.removeItem(at: path)
            } catch {
                logger.error("Could not delete the old history file: \(error)")
            }
        }
    }

    private func report(_ event: SyncEvent) {
        if isSyncing { onSyncEvent(event) }
    }

    private static func container(at url: URL, cloudContainer: String? = nil) throws -> ModelContainer {
        try ModelContainer(
            for: ClipboardItem.self,
            configurations: ModelConfiguration(
                url: url, cloudKitDatabase: cloudContainer.map { .private($0) } ?? .none)
        )
    }
}
