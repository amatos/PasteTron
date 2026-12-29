import CloudKit
import Security

/// What all synced Macs agree on. It is stored apart from history, so that it survives when history is
/// deleted from iCloud.
struct CloudState: Equatable {
    /// Changes whenever history is deleted from iCloud. A Mac that remembers another value must not sync,
    /// because it would upload its history again.
    var historyID: UUID
    /// Nil if history was deleted from iCloud and no Mac has turned sync on since.
    var limits: HistoryLimits?
}

/// The parts of iCloud that SwiftData does not handle.
protocol CloudStore {
    /// Throws if this Mac can't use iCloud.
    func checkAccount() async throws
    /// Returns nil only if iCloud answered that there is nothing. Not being able to ask is an error.
    func loadState() async throws -> CloudState?
    func saveState(_ state: CloudState) async throws
    func hasHistory() async throws -> Bool
    func deleteHistory() async throws
    /// Whether any Mac, including this one, changed the history in iCloud since `token` was returned.
    func historyChanges(since token: Data?) async throws -> (token: Data, isChanged: Bool)
}

enum CloudError: LocalizedError {
    case noAccount
    case noConnection

    var errorDescription: String? {
        switch self {
        case .noAccount:
            String(localized: "iCloud is not available. Check that you are signed in to iCloud in System Settings.")
        case .noConnection:
            String(localized: "Can't reach iCloud. Check your internet connection.")
        }
    }

    /// CloudKit describes network problems only by an error number.
    static func readable(_ error: any Error) -> any Error {
        switch (error as? CKError)?.code {
        case .networkFailure, .networkUnavailable: noConnection
        default: error
        }
    }
}

struct CloudKitStore: CloudStore {
    /// The container that this build may use, or nil if it was signed without iCloud access. Using
    /// CloudKit without access would crash the app.
    static let containerIdentifier: String? = {
        guard let task = SecTaskCreateFromSelf(nil) else { return nil }
        let key = "com.apple.developer.icloud-container-identifiers" as CFString
        return (SecTaskCopyValueForEntitlement(task, key, nil) as? [String])?.first
    }()

    /// Where SwiftData keeps the synced history.
    private static let historyZone = CKRecordZone.ID(zoneName: "com.apple.coredata.cloudkit.zone")
    private static let stateZone = CKRecordZone.ID(zoneName: "Settings")
    private static let stateID = CKRecord.ID(recordName: "syncState", zoneID: stateZone)

    private enum Field {
        static let historyID = "historyID"
        static let days = "days"
        static let size = "size"
    }

    private let container: CKContainer
    private var database: CKDatabase { container.privateCloudDatabase }

    init(containerIdentifier: String) {
        container = CKContainer(identifier: containerIdentifier)
    }

    func checkAccount() async throws {
        guard try await container.accountStatus() == .available else { throw CloudError.noAccount }
    }

    func loadState() async throws -> CloudState? {
        guard let record = try await stateRecord() else { return nil }
        guard let id = (record[Field.historyID] as? String).flatMap(UUID.init) else { return nil }
        var limits: HistoryLimits?
        if let days = record[Field.days] as? Int, let size = record[Field.size] as? Int {
            limits = HistoryLimits(days: days, size: size)
        }
        return CloudState(historyID: id, limits: limits)
    }

    func saveState(_ state: CloudState) async throws {
        let record: CKRecord
        if let existing = try await stateRecord() {
            record = existing
        } else {
            _ = try await database.save(CKRecordZone(zoneID: Self.stateZone))
            record = CKRecord(recordType: "SyncState", recordID: Self.stateID)
        }
        record[Field.historyID] = state.historyID.uuidString
        record[Field.days] = state.limits?.days
        record[Field.size] = state.limits?.size
        // Fails if another Mac saved in the meantime, so that no change is lost without notice.
        _ = try await database.save(record)
    }

    func hasHistory() async throws -> Bool {
        do {
            _ = try await database.recordZone(for: Self.historyZone)
            return true
        } catch let error as CKError where Self.isMissing(error) {
            return false
        }
    }

    func deleteHistory() async throws {
        do {
            _ = try await database.deleteRecordZone(withID: Self.historyZone)
        } catch let error as CKError where Self.isMissing(error) {
            // Already deleted.
        }
    }

    func historyChanges(since token: Data?) async throws -> (token: Data, isChanged: Bool) {
        var current = try token.flatMap {
            try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0)
        }
        var isChanged = false
        var isMoreComing = true
        while isMoreComing {
            do {
                let changes = try await database.databaseChanges(since: current)
                if changes.modifications.contains(where: { $0.zoneID.zoneName == Self.historyZone.zoneName }) {
                    isChanged = true
                }
                current = changes.changeToken
                isMoreComing = changes.moreComing
            } catch let error as CKError where error.code == .changeTokenExpired && current != nil {
                current = nil
            }
        }
        guard let current else { throw CKError(.internalError) }
        return (try NSKeyedArchiver.archivedData(withRootObject: current, requiringSecureCoding: true), isChanged)
    }

    private func stateRecord() async throws -> CKRecord? {
        do {
            return try await database.record(for: Self.stateID)
        } catch let error as CKError where Self.isMissing(error) {
            return nil
        }
    }

    private static func isMissing(_ error: CKError) -> Bool {
        [.unknownItem, .zoneNotFound, .userDeletedZone].contains(error.code)
    }
}
