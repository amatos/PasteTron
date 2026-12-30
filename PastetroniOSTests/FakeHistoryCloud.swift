import CloudKit
import Foundation

@testable import PastetroniOS

/// Stands in for iCloud and the Macs that sync with it. Like CloudKit, it answers with only the fields
/// that were asked for, and with what changed since a token.
@MainActor
final class FakeHistoryCloud: HistoryCloud {
    private enum Change {
        case saved(CKRecord)
        case removed(CKRecord.ID)

        var id: CKRecord.ID {
            switch self {
            case .saved(let record): record.recordID
            case .removed(let id): id
            }
        }
    }

    var accountID: String? = "account"
    var accountError: (any Error)?
    var state: CloudState? = CloudState(historyID: UUID(), limits: HistoryLimits(days: 1, size: 250_000_000))
    var isOffline = false
    /// Items that can't be read right now.
    var unreadable: Set<String> = []
    /// Thrown once by the next request for changes.
    var changesError: CKError?
    var pageSize = 100
    /// Runs while an answer with changes is on its way.
    var duringChanges: () async -> Void = {}
    /// The tokens of all requests for changes.
    private(set) var requests: [Data?] = []
    private(set) var callCount = 0
    private(set) var downloads = 0
    private(set) var sent: [CKRecord] = []
    /// What was changed besides the items, in order.
    private(set) var steps: [String] = []
    var stateError: CKError?
    var breaksAfterState = false
    /// Why iCloud refuses entries, by name.
    var refused: [String: CKError] = [:]
    /// Runs while a download is under way.
    var duringDownload: () async -> Void = {}
    /// Runs once, just before changes arrive.
    var beforeSend: () async -> Void = {}
    /// Whether the connection breaks after changes arrived, but before the device hears about it.
    var losesAnswers = false
    /// The position in the log of the latest version of each record that the device fetched.
    private var known: [String: Int] = [:]
    private var log: [Change] = []
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    isolated deinit { try? FileManager.default.removeItem(at: folder) }

    var zone: CKRecordZone.ID { HistoryRecord.zoneID(of: state!.historyID) }

    // MARK: What the Macs do

    func save(_ item: ClipboardItem) throws {
        let id = CKRecord.ID(recordName: item.syncID!, zoneID: zone)
        save(try HistoryRecord.record(for: item, id: id, folder: folder))
    }

    func save(_ record: CKRecord) { add(.saved(record)) }

    func delete(_ item: ClipboardItem) {
        let id = CKRecord.ID(recordName: item.syncID!, zoneID: zone)
        let deletion = ItemDeletion(syncID: item.syncID!, date: .now, cloudRecord: nil)
        add(.saved(HistoryRecord.record(for: deletion, id: id)))
    }

    func removeRecord(of item: ClipboardItem) { add(.removed(CKRecord.ID(recordName: item.syncID!, zoneID: zone))) }

    /// Forgets the item without a trace, as when a token is too old to tell what was removed.
    func forget(_ item: ClipboardItem) { log.removeAll { $0.id.recordName == item.syncID } }

    private func add(_ change: Change) {
        // CloudKit reports only the latest change of each record. The log keeps its length, because tokens
        // are positions in it.
        log.append(change)
    }

    // MARK: HistoryCloud

    func account() async throws -> String? {
        try connect()
        if let accountError { throw accountError }
        return accountID
    }

    func loadState() async throws -> CloudState? {
        try connect()
        return state
    }

    func saveState(_ state: CloudState) async throws {
        try connect()
        if let error = stateError {
            // The connection can also break after iCloud accepted the change.
            if losesAnswers { self.state = state }
            stateError = nil
            throw error
        }
        self.state = state
        steps.append("save")
        if breaksAfterState { isOffline = true }
    }

    func deleteUnusedHistories() async throws {
        try connect()
        steps.append("delete")
        if state?.limits == nil { log = [] }
    }

    func changes(in zone: CKRecordZone.ID, since token: Data?) async throws -> HistoryChanges {
        try connect()
        requests.append(token)
        if let error = changesError {
            changesError = nil
            throw error
        }
        let start = token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        let end = min(start + pageSize, log.count)
        var changes = HistoryChanges(token: Data("\(end)".utf8), isLast: end == log.count)
        for (position, change) in zip(start..<end, log[start..<end]) where change.id.zoneID == zone {
            known[change.id.recordName] = position
            switch change {
            case .saved(let record) where unreadable.contains(record.recordID.recordName):
                changes.failure = CKError(.assetNotAvailable)
            case .saved(let record): changes.records.append(partial(record))
            case .removed(let id): changes.removed.append(id)
            }
        }
        await duringChanges()
        return changes
    }

    func record(_ id: CKRecord.ID, onProgress: @escaping @MainActor (Double) -> Void) async throws -> CKRecord {
        try connect()
        downloads += 1
        onProgress(0.5)
        await duringDownload()
        guard case .saved(let record) = latest(id.recordName) else { throw CKError(.unknownItem) }
        return record
    }

    /// Like CloudKit, refuses changes to a record whose latest version the device doesn't know.
    func send(_ records: [CKRecord], removing removed: [CKRecord.ID]) async throws -> SendResults {
        try connect()
        await beforeSend()
        beforeSend = {}
        var results = SendResults()
        for record in records {
            let id = record.recordID
            let known = known[id.recordName]
            if let error = refused[id.recordName] {
                results.saved[id] = .failure(error)
            } else if let position = log.lastIndex(where: { $0.id == id }), position != known {
                results.saved[id] = .failure(CKError(.serverRecordChanged))
            } else {
                add(.saved(try stored(record)))
                sent.append(record)
                results.saved[id] = .success(record)
                if losesAnswers { throw CKError(.networkFailure) }
            }
        }
        for id in removed {
            add(.removed(id))
            results.removed[id] = .success(())
        }
        return results
    }

    /// The device deletes its files after the upload.
    private func stored(_ record: CKRecord) throws -> CKRecord {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for key in record.allKeys() {
            guard let file = record[key] as? CKAsset, let url = file.fileURL else { continue }
            let copy = folder.appending(path: UUID().uuidString)
            try FileManager.default.copyItem(at: url, to: copy)
            record[key] = CKAsset(fileURL: copy)
        }
        return record
    }

    private func latest(_ name: String) -> Change? { log.last { $0.id.recordName == name } }

    private func connect() throws {
        callCount += 1
        if isOffline { throw CKError(.networkUnavailable) }
    }

    private func partial(_ record: CKRecord) -> CKRecord {
        let copy = CKRecord(recordType: record.recordType, recordID: record.recordID)
        for key in HistoryRecord.keysWithoutLargeContent {
            if let file = record[key] as? CKAsset {
                copy[key] = file
            } else {
                copy.encryptedValues[key] = record.encryptedValues[key]
            }
        }
        return copy
    }
}
