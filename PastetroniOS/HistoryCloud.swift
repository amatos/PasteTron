import CloudKit
import Synchronization

/// One answer from iCloud with what changed in a history.
struct HistoryChanges {
    var records: [CKRecord] = []
    var removed: [CKRecord.ID] = []
    /// Why some items could not be read.
    var failure: (any Error)?
    /// Marks how far this answer goes. The next request continues from there.
    var token: Data
    var isLast = true
}

/// How iCloud answered to each change.
struct SendResults {
    var saved: [CKRecord.ID: Result<CKRecord, any Error>] = [:]
    var removed: [CKRecord.ID: Result<Void, any Error>] = [:]
}

/// What this device needs from iCloud.
protocol HistoryCloud {
    /// Identifies the iCloud account, or nil if this app can't use one. Only throws if that is temporary.
    func account() async throws -> String?
    /// Returns nil only if iCloud answered that there is nothing.
    func loadState() async throws -> CloudState?
    func saveState(_ state: CloudState) async throws
    /// Deletes every history, except for one that is still in use according to the state.
    func deleteUnusedHistories() async throws
    /// Leaves out content that can be large. Without a token, all items count as changed.
    func changes(in zone: CKRecordZone.ID, since token: Data?) async throws -> HistoryChanges
    /// Downloads an item with all of its content. The progress goes from 0 to 1.
    func record(_ id: CKRecord.ID, onProgress: @escaping @MainActor (Double) -> Void) async throws -> CKRecord
    /// Refuses to replace records that have changed since this device last saw them.
    func send(_ records: [CKRecord], removing removed: [CKRecord.ID]) async throws -> SendResults
}

struct CloudKitHistory: HistoryCloud {
    /// The container that this build may use, or nil if it was signed without iCloud access. Using
    /// CloudKit without access would crash the app.
    static var containerIdentifier: String? {
        let identifier = Bundle.main.object(forInfoDictionaryKey: "CloudContainerIdentifier") as? String
        return identifier.flatMap { $0.isEmpty ? nil : $0 }
    }

    private let container: CKContainer
    private let store: CloudKitStore

    init(containerIdentifier: String) {
        container = CKContainer(identifier: containerIdentifier)
        store = CloudKitStore(containerIdentifier: containerIdentifier)
    }

    func account() async throws -> String? {
        switch try await container.accountStatus() {
        case .available: try await container.userRecordID().recordName
        case .noAccount, .restricted: nil
        case .couldNotDetermine, .temporarilyUnavailable: throw CKError(.accountTemporarilyUnavailable)
        @unknown default: throw CKError(.accountTemporarilyUnavailable)
        }
    }

    func loadState() async throws -> CloudState? { try await store.loadState() }
    func saveState(_ state: CloudState) async throws { try await store.saveState(state) }
    func deleteUnusedHistories() async throws { try await store.deleteUnusedHistories() }

    func changes(in zone: CKRecordZone.ID, since token: Data?) async throws -> HistoryChanges {
        let token = try token.flatMap {
            try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0)
        }
        let answer = try await store.database.recordZoneChanges(
            inZoneWith: zone, since: token, desiredKeys: HistoryRecord.keysWithoutLargeContent)
        var changes = HistoryChanges(
            removed: answer.deletions.map(\.recordID),
            token: try NSKeyedArchiver.archivedData(withRootObject: answer.changeToken, requiringSecureCoding: true),
            isLast: !answer.moreComing)
        for result in answer.modificationResultsByID.values {
            switch result {
            case .success(let modification): changes.records.append(modification.record)
            case .failure(let error): changes.failure = error
            }
        }
        return changes
    }

    func record(_ id: CKRecord.ID, onProgress: @escaping @MainActor (Double) -> Void) async throws -> CKRecord {
        let operation = CKFetchRecordsOperation(recordIDs: [id])
        operation.qualityOfService = .userInitiated
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                Self.follow(operation, onProgress: onProgress) { continuation.resume(with: $0) }
                store.database.add(operation)
            }
        } onCancel: {
            operation.cancel()
        }
    }

    /// CloudKit calls these blocks on its own queue, so they must not belong to the main actor.
    static func follow(
        _ operation: CKFetchRecordsOperation, onProgress: @escaping @MainActor (Double) -> Void,
        onResult: @escaping @Sendable (Result<CKRecord, any Error>) -> Void
    ) {
        operation.perRecordProgressBlock = { @Sendable _, progress in Task { @MainActor in onProgress(progress) } }
        // The other blocks run one after the other, but only the last one always runs.
        let answer = Mutex<Result<CKRecord, any Error>?>(nil)
        operation.perRecordResultBlock = { @Sendable _, result in answer.withLock { $0 = result } }
        operation.fetchRecordsResultBlock = { @Sendable result in
            if case .failure(let error) = result, (error as? CKError)?.code != .partialFailure {
                onResult(.failure(error))
            } else {
                onResult(answer.withLock { $0 } ?? .failure(CKError(.unknownItem)))
            }
        }
    }

    func send(_ records: [CKRecord], removing removed: [CKRecord.ID]) async throws -> SendResults {
        let answer = try await store.database.modifyRecords(
            saving: records, deleting: removed, savePolicy: .ifServerRecordUnchanged, atomically: false)
        return SendResults(saved: answer.saveResults, removed: answer.deleteResults)
    }
}
