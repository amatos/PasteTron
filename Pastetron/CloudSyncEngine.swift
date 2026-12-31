import CloudKit
import os

/// What the user or `SyncController` needs to know about syncing.
enum SyncEvent {
    enum Deletion {
        /// Pastetron deleted the history on another Mac.
        case byPastetron
        /// The user deleted Pastetron's data in System Settings, or reset the encrypted data in iCloud.
        case byUser
    }

    case uploaded
    case uploadFailed(any Error)
    /// An upload has to wait for the connection.
    case disconnected
    case historyDeleted(Deletion)
    /// The user signed out of iCloud, or turned it off for Pastetron. The engine can't tell which.
    case accessLost
    /// The user signed in to another iCloud account.
    case accountChanged
}

/// Sends and fetches history while sync is on.
protocol SyncEngine: AnyObject {
    /// Returns after all changes in iCloud were applied to the history on this Mac.
    func fetch() async throws
    /// Uploads soon what iCloud does not have yet.
    func send()
    /// Nothing is applied or sent after this.
    func stop()
}

/// Connects `SyncedHistory` to Apple's sync engine.
final class CloudSyncEngine: SyncEngine, CKSyncEngineDelegate {
    private let history: SyncedHistory
    private let onEvent: (SyncEvent) -> Void
    private var engine: CKSyncEngine?
    /// Files for the records that are being uploaded.
    private let folder = FileManager.default.temporaryDirectory.appending(path: "Uploads")
    private let logger = Logger(subsystem: "Pastetron", category: "sync")

    init(database: CKDatabase, history: SyncedHistory, onEvent: @escaping (SyncEvent) -> Void) {
        self.history = history
        self.onEvent = onEvent
        deleteFiles()
        // Without a readable state, the engine fetches everything again, which changes nothing.
        let state = history.engineState.flatMap {
            try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0)
        }
        var configuration = CKSyncEngine.Configuration(database: database, stateSerialization: state, delegate: self)
        // Otherwise `fetchChanges` asks iCloud only if macOS announced a change, which is not reliable.
        // `SyncController` decides when to sync instead.
        configuration.automaticallySync = false
        engine = CKSyncEngine(configuration)
    }

    // The engine must not be asked to sync by the task that handles its events, so both of these use
    // tasks of their own.

    func fetch() async throws {
        guard let engine else { return }
        try await Task.detached { try await engine.fetchChanges() }.value
    }

    func send() {
        guard let engine, queueChanges() else { return }
        let sending = Task.detached { try await engine.sendChanges() }
        Task {
            do {
                try await sending.value
            } catch {
                // Other failures are also reported for each item.
                logger.notice("Could not send all changes: \(error)")
                if self.engine === engine, case CloudError.noConnection = CloudError.readable(error) {
                    onEvent(.disconnected)
                }
            }
        }
    }

    func stop() {
        guard let engine else { return }
        self.engine = nil
        Task.detached { await engine.cancelOperations() }
    }

    @discardableResult
    private func queueChanges() -> Bool {
        let changes = history.pendingChanges()
        if !changes.isEmpty { engine?.state.add(pendingRecordZoneChanges: changes) }
        return !changes.isEmpty
    }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard syncEngine === engine else { return }
        switch event {
        case .stateUpdate(let update):
            do {
                history.engineState = try JSONEncoder().encode(update.stateSerialization)
            } catch {
                logger.error("Could not store the sync state: \(error)")
            }
        case .accountChange(let change):
            switch change.changeType {
            // Also happens when the engine starts for the first time.
            case .signIn: break
            case .signOut: onEvent(.accessLost)
            case .switchAccounts: onEvent(.accountChanged)
            @unknown default: onEvent(.accessLost)
            }
        case .fetchedDatabaseChanges(let changes):
            guard let deletion = changes.deletions.first(where: { $0.zoneID == history.zoneID }) else { return }
            switch deletion.reason {
            case .deleted: onEvent(.historyDeleted(.byPastetron))
            // Apple requires apps to delete their local data in these cases.
            case .purged, .encryptedDataReset: onEvent(.historyDeleted(.byUser))
            @unknown default: onEvent(.historyDeleted(.byPastetron))
            }
        case .fetchedRecordZoneChanges(let changes):
            history.apply(changes.modifications.map(\.record), removed: changes.deletions.map(\.recordID))
        case .sentRecordZoneChanges(let changes):
            handle(changes)
        case .didSendChanges:
            deleteFiles()
        default:
            break
        }
    }

    private func handle(_ changes: CKSyncEngine.Event.SentRecordZoneChanges) {
        changes.savedRecords.forEach(history.didUpload)
        if !changes.deletedRecordIDs.isEmpty { history.apply([], removed: changes.deletedRecordIDs) }

        var newerRecords: [CKRecord] = []
        var needsRetry = !changes.savedRecords.isEmpty
        var failure: CKError?
        for failed in changes.failedRecordSaves {
            switch Self.response(to: failed.error.code) {
            case .takeNewerRecord:
                if let record = failed.error.serverRecord { newerRecords.append(record) }
            case .createAgain:
                history.forgetRecord(failed.record.recordID)
                needsRetry = true
            case .report:
                failure = failed.error
            case .waitForConnection:
                onEvent(.disconnected)
            case .tryAtNextCheck:
                break
            }
        }
        if !newerRecords.isEmpty {
            history.apply(newerRecords)
            needsRetry = true
        }
        if let failure {
            onEvent(.uploadFailed(failure))
        } else if !changes.savedRecords.isEmpty {
            onEvent(.uploaded)
        }
        // Not after other failures, which would repeat immediately.
        if needsRetry, failure == nil { queueChanges() }
    }

    enum UploadResponse: Equatable {
        case takeNewerRecord, createAgain, report, waitForConnection, tryAtNextCheck
    }

    /// What to do about a record that iCloud refused. Separate from `handle` so that tests can call it.
    static func response(to code: CKError.Code) -> UploadResponse {
        switch code {
        case .serverRecordChanged: .takeNewerRecord
        case .unknownItem: .createAgain
        // The next fetch tells why the history is gone.
        case .zoneNotFound, .userDeletedZone: .report
        case .networkFailure, .networkUnavailable: .waitForConnection
        // Temporary, so the next check tries again.
        case .notAuthenticated, .accountTemporarilyUnavailable, .requestRateLimited, .serviceUnavailable,
            .zoneBusy, .operationCancelled, .batchRequestFailed:
            .tryAtNextCheck
        default: .report
        }
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard syncEngine === engine else { return nil }
        // The previous batch is done.
        deleteFiles()
        let changes = syncEngine.state.pendingRecordZoneChanges.filter(context.options.scope.contains)
        // Limits how many images are copied to files at a time.
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: Array(changes.prefix(100))) { id in
            await self.history.prepareUpload(of: id)
            return await self.record(for: id, syncEngine: syncEngine)
        }
    }

    private func record(for id: CKRecord.ID, syncEngine: CKSyncEngine) -> CKRecord? {
        let record = history.record(for: id, folder: folder)
        if record == nil { syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)]) }
        return record
    }

    private func deleteFiles() {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            logger.error("Could not delete uploaded files: \(error)")
        }
    }
}
