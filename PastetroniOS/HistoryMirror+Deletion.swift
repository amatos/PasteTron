import CloudKit
import SwiftData

/// Why history could not be deleted from iCloud.
enum DeletionError: LocalizedError {
    case noAccount
    case noConnection
    case failed(String)
    /// iCloud accepted the deletion, but part of the data is still there.
    case incomplete

    var errorDescription: String? {
        switch self {
        case .noAccount: String(localized: "PasteTron can't use iCloud, so nothing was deleted.")
        case .noConnection: String(localized: "PasteTron can't reach iCloud, so nothing was deleted.")
        case .failed(let reason): String(localized: "Nothing was deleted. \(reason)")
        case .incomplete:
            String(
                localized:
                    "Sync is off on all devices, but the deletion is not complete yet. PasteTron finishes it as soon as it can reach iCloud while it is open."
            )
        }
    }
}

extension HistoryMirror {
    /// Deletes history from iCloud and turns sync off on all devices. Without a connection, nothing is
    /// deleted, now or later.
    func deleteFromCloud() async throws {
        if let deletionTask { return try await deletionTask.value }
        // Its answers would be out of date.
        refreshing?.cancel()
        // Not part of the caller's task, so that closing the settings doesn't interrupt it.
        let task = Task {
            defer { deletionTask = nil }
            try await startDeletion()
        }
        deletionTask = task
        try await task.value
    }

    private func startDeletion() async throws {
        guard let cloud else { throw DeletionError.noAccount }
        let id = UUID()
        do {
            guard try await cloud.account() != nil else { throw DeletionError.noAccount }
            // Remembered first, because the answer to the next step can get lost.
            try progress().deletionID = id
            try save()
            // The other devices stop syncing when they see the new ID, so it must be there first.
            try await cloud.saveState(CloudState(historyID: id, limits: nil))
        } catch let error as DeletionError {
            throw error
        } catch {
            context.rollback()
            // Asks whether iCloud accepted it anyway. If it can't be asked now, the next refresh does.
            guard let state = try? await cloud.loadState(), state.historyID == id else {
                if case CloudError.noConnection = CloudError.readable(error) { throw DeletionError.noConnection }
                throw DeletionError.failed(error.localizedDescription)
            }
        }
        try erase(progress())
        try save()
        status = .syncOff
        do {
            try await finishDeletion(cloud)
        } catch {
            logger.error("Could not finish deleting history from iCloud: \(error)")
            throw DeletionError.incomplete
        }
    }

    /// If a Mac turned sync on again in the meantime, its history stays.
    func finishDeletion(_ cloud: any HistoryCloud) async throws {
        try await cloud.deleteUnusedHistories()
        try progress().deletionID = nil
        try save()
    }
}
