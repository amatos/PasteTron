import CloudKit
import Security

/// Pastetron's data in iCloud, for a Mac that keeps its history in sync with it.
protocol SyncingCloudStore: CloudStore {
    /// Syncs until the engine is stopped or released.
    func startSync(of history: SyncedHistory, onEvent: @escaping (SyncEvent) -> Void) -> any SyncEngine
}

extension CloudKitStore: SyncingCloudStore {
    /// The container that this build may use, or nil if it was signed without iCloud access. Using
    /// CloudKit without access would crash the app.
    static let containerIdentifier: String? = {
        guard let task = SecTaskCreateFromSelf(nil) else { return nil }
        let key = "com.apple.developer.icloud-container-identifiers" as CFString
        return (SecTaskCopyValueForEntitlement(task, key, nil) as? [String])?.first
    }()

    func startSync(of history: SyncedHistory, onEvent: @escaping (SyncEvent) -> Void) -> any SyncEngine {
        CloudSyncEngine(database: database, history: history, onEvent: onEvent)
    }
}
