import CloudKit
import Foundation
import SwiftData
import Testing

@testable import Pastetron

/// Stands in for iCloud. SwiftData's own syncing is not part of these tests.
private final class FakeCloud: CloudStore {
    enum Failure: Error { case offline }

    var state: CloudState?
    var isNetworkDown = false
    var isOffline = false
    /// Goes up when a Mac changes history.
    var version = 0
    /// How often an upload that was under way brings deleted history back.
    var lateUploads = 0
    private(set) var isHistoryStored = true
    /// What was changed, in order.
    private(set) var log: [String] = []
    /// Runs while an answer is on its way.
    var duringLoad: () async -> Void = {}

    init(state: CloudState? = nil) { self.state = state }

    func checkAccount() async throws { try connect() }

    func loadState() async throws -> CloudState? {
        try connect()
        let answer = state
        await duringLoad()
        return answer
    }

    func saveState(_ state: CloudState) async throws {
        try connect()
        self.state = state
        log.append("save")
    }

    func hasHistory() async throws -> Bool {
        try connect()
        if !isHistoryStored, lateUploads > 0 {
            lateUploads -= 1
            isHistoryStored = true
        }
        return isHistoryStored
    }

    func deleteHistory() async throws {
        try connect()
        isHistoryStored = false
        log.append("delete")
    }

    func historyChanges(since token: Data?) async throws -> (token: Data, isChanged: Bool) {
        try connect()
        let current = Data("\(version)".utf8)
        return (current, token != current)
    }

    private func connect() throws {
        if isNetworkDown { throw CKError(.networkFailure) }
        if isOffline { throw Failure.offline }
    }
}

@MainActor
private final class SyncEnvironment {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let settings: AppSettings
    let database: HistoryDatabase
    let store: HistoryStore
    let sync: SyncController
    let cloud: FakeCloud
    private let suiteName = UUID().uuidString

    init(cloud: FakeCloud = FakeCloud()) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.cloud = cloud
        settings = AppSettings(defaults: UserDefaults(suiteName: suiteName)!)
        database = try HistoryDatabase(settings: settings, folder: folder)
        store = HistoryStore(context: database.container.mainContext, settings: settings)
        sync = SyncController(
            settings: settings, store: store, database: database, cloud: cloud, deletionCheckInterval: .milliseconds(10))
    }

    func waitForDeletion() async throws {
        for _ in 0..<300 where settings.isCloudDeletionPending { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!settings.isCloudDeletionPending)
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func texts() throws -> [String] {
        try database.container.mainContext.fetch(
            FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.copiedAt, order: .reverse)])
        ).map(\.text)
    }
}

@MainActor
struct SyncControllerTests {
    private let month = HistoryLimits(days: 30, size: 500_000_000)

    @Test func theFirstMacSharesItsLimits() async throws {
        let environment = try SyncEnvironment()
        #expect(try await environment.sync.cloudLimits() == nil)
        try await environment.sync.turnOn(limits: month)
        #expect(environment.cloud.state?.limits == month)
        #expect(environment.cloud.state?.historyID == environment.settings.syncedHistoryID)
        #expect(environment.settings.historyLimits == month)
        #expect(environment.sync.isOn)
        #expect(environment.sync.isConnected)
    }

    @Test func joiningKeepsTheHistoryIDOfTheOtherMacs() async throws {
        let id = UUID()
        let environment = try SyncEnvironment(cloud: FakeCloud(state: CloudState(historyID: id, limits: month)))
        #expect(try await environment.sync.cloudLimits() == month)
        try await environment.sync.turnOn(limits: month)
        #expect(environment.settings.syncedHistoryID == id)
        #expect(environment.cloud.state?.historyID == id)
    }

    @Test func turningOnMovesHistoryToANewFile() async throws {
        let environment = try SyncEnvironment()
        let image = Data(repeating: 1, count: 2_000_000)
        environment.store.add(CapturedContent(text: "text"), from: "com.example.app", at: .now)
        environment.store.add(
            CapturedContent(image: CapturedImage(data: image, type: "public.png")), at: .now.addingTimeInterval(-60))
        let oldFile = environment.settings.historyFile
        let oldIDs = try environment.database.container.mainContext.fetch(FetchDescriptor<ClipboardItem>()).map(\.syncID)

        try await environment.sync.turnOn(limits: month)
        let items = try environment.database.container.mainContext.fetch(
            FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.copiedAt, order: .reverse)]))
        #expect(items.map(\.text) == ["text", ""])
        #expect(items.first?.sourceApp == "com.example.app")
        #expect(items.last?.imageData == image)
        #expect(Set(items.map(\.syncID)).isDisjoint(with: oldIDs))

        let files = try FileManager.default.contentsOfDirectory(atPath: environment.folder.path)
        #expect(environment.settings.historyFile != oldFile)
        #expect(files.contains(environment.settings.historyFile))
        #expect(!files.contains { $0.contains(oldFile.replacing(".store", with: "")) })

        // New copies go to the new file.
        environment.store.add(CapturedContent(text: "later"))
        #expect(try environment.texts() == ["later", "text", ""])
    }

    @Test func nothingChangesWhenICloudCannotBeReached() async throws {
        let environment = try SyncEnvironment()
        environment.cloud.isOffline = true
        await #expect(throws: FakeCloud.Failure.self) { try await environment.sync.cloudLimits() }
        await #expect(throws: FakeCloud.Failure.self) { try await environment.sync.turnOn(limits: month) }
        #expect(!environment.sync.isOn)
        #expect(environment.settings.historyLimits != month)
        #expect(environment.settings.historyFile == "default.store")
    }

    @Test func adoptsLimitsThatAnotherMacChanged() async throws {
        let environment = try SyncEnvironment()
        try await environment.sync.turnOn(limits: month)
        environment.cloud.state?.limits = HistoryLimits(days: 7, size: 250_000_000)
        #expect(await environment.sync.refresh())
        #expect(environment.settings.historyLimits == HistoryLimits(days: 7, size: 250_000_000))
    }

    @Test func changingLimitsSharesThem() async throws {
        let environment = try SyncEnvironment()
        try await environment.sync.turnOn(limits: month)
        let week = HistoryLimits(days: 7, size: 250_000_000)
        try await environment.sync.changeLimits(to: week)
        #expect(environment.cloud.state?.limits == week)
        #expect(environment.settings.historyLimits == week)

        environment.cloud.isOffline = true
        await #expect(throws: FakeCloud.Failure.self) { try await environment.sync.changeLimits(to: month) }
        #expect(environment.settings.historyLimits == week)
    }

    @Test func changingLimitsWithoutSyncStaysLocal() async throws {
        let environment = try SyncEnvironment()
        try await environment.sync.changeLimits(to: month)
        #expect(environment.settings.historyLimits == month)
        #expect(environment.cloud.log.isEmpty)
    }

    @Test func anOutdatedAnswerDoesNotUndoALocalChange() async throws {
        let environment = try SyncEnvironment()
        try await environment.sync.turnOn(limits: HistoryLimits(days: 7, size: 250_000_000))
        environment.cloud.duringLoad = { [unowned environment] in
            environment.cloud.duringLoad = {}
            try? await environment.sync.changeLimits(to: month)
        }
        #expect(await !environment.sync.refresh())
        #expect(environment.settings.historyLimits == month)
    }

    @Test func turningOffKeepsBothCopies() async throws {
        let environment = try SyncEnvironment()
        environment.store.add(CapturedContent(text: "text"))
        try await environment.sync.turnOn(limits: month)
        try environment.sync.turnOff()
        #expect(!environment.sync.isOn)
        #expect(!environment.sync.isConnected)
        #expect(try environment.texts() == ["text"])
        #expect(environment.cloud.state?.limits == month)
        #expect(environment.cloud.log == ["save"])
    }

    @Test func deletingFromICloudWarnsOtherMacsFirst() async throws {
        let environment = try SyncEnvironment()
        environment.store.add(CapturedContent(text: "text"))
        try await environment.sync.turnOn(limits: month)
        let id = environment.settings.syncedHistoryID
        try await environment.sync.deleteFromCloud()
        #expect(environment.cloud.log == ["save", "save", "delete"])
        #expect(environment.cloud.state?.historyID != id)
        #expect(environment.cloud.state?.limits == nil)
        #expect(!environment.sync.isOn)
        #expect(try environment.texts() == ["text"])
    }

    @Test func deletingFromICloudWorksWithSyncOff() async throws {
        let environment = try SyncEnvironment(
            cloud: FakeCloud(state: CloudState(historyID: UUID(), limits: month)))
        try await environment.sync.deleteFromCloud()
        #expect(environment.cloud.log == ["save", "delete"])
    }

    @Test(arguments: [true, false])
    func stopsSyncingAfterAnotherMacDeletedTheHistory(isStateLeft: Bool) async throws {
        let environment = try SyncEnvironment()
        environment.store.add(CapturedContent(text: "text"))
        try await environment.sync.turnOn(limits: month)
        // Without a state, everything was deleted in System Settings.
        environment.cloud.state = isStateLeft ? CloudState(historyID: UUID(), limits: nil) : nil
        #expect(await !environment.sync.refresh())
        #expect(!environment.sync.isOn)
        #expect(!environment.sync.isConnected)
        #expect(environment.sync.message != nil)
        #expect(try environment.texts() == ["text"])
        // Removes what this Mac may have uploaded again.
        try await environment.waitForDeletion()
        #expect(!environment.cloud.isHistoryStored)
    }

    @Test func deletesHistoryAgainIfALateUploadBringsItBack() async throws {
        let environment = try SyncEnvironment()
        try await environment.sync.turnOn(limits: month)
        environment.cloud.lateUploads = 2
        try await environment.sync.deleteFromCloud()
        try await environment.waitForDeletion()
        #expect(!environment.cloud.isHistoryStored)
        #expect(environment.cloud.log.filter { $0 == "delete" }.count == 3)
    }

    @Test func finishesADeletionAfterARestart() async throws {
        let environment = try SyncEnvironment()
        environment.settings.isCloudDeletionPending = true
        let sync = SyncController(
            settings: environment.settings, store: environment.store, database: environment.database,
            cloud: environment.cloud, deletionCheckInterval: .milliseconds(10))
        try await environment.waitForDeletion()
        #expect(!sync.isOn)
        #expect(!environment.cloud.isHistoryStored)
    }

    @Test func aPendingDeletionSparesHistoryThatAnotherMacStarted() async throws {
        let environment = try SyncEnvironment(
            cloud: FakeCloud(state: CloudState(historyID: UUID(), limits: HistoryLimits(days: 7, size: 250_000_000))))
        environment.settings.isCloudDeletionPending = true
        let sync = SyncController(
            settings: environment.settings, store: environment.store, database: environment.database,
            cloud: environment.cloud, deletionCheckInterval: .milliseconds(10))
        try await environment.waitForDeletion()
        #expect(!sync.isOn)
        #expect(environment.cloud.isHistoryStored)
    }

    @Test func leavesHistoryThatAnotherMacStartedAfterADeletion() async throws {
        let environment = try SyncEnvironment()
        try await environment.sync.turnOn(limits: month)
        environment.cloud.state = CloudState(historyID: UUID(), limits: month)
        #expect(await !environment.sync.refresh())
        #expect(!environment.sync.isOn)
        #expect(!environment.cloud.log.contains("delete"))
    }

    @Test func afterLaunchSyncWaitsForICloudAndForHistoryToClose() async throws {
        let environment = try SyncEnvironment()
        try await environment.sync.turnOn(limits: month)

        let database = try HistoryDatabase(settings: environment.settings, folder: environment.folder)
        let store = HistoryStore(context: database.container.mainContext, settings: environment.settings)
        let sync = SyncController(
            settings: environment.settings, store: store, database: database, cloud: environment.cloud)
        #expect(sync.isOn)
        #expect(!sync.isConnected)

        environment.cloud.isOffline = true
        #expect(await !sync.refresh())
        #expect(sync.isOn)
        #expect(!sync.isConnected)

        environment.cloud.isOffline = false
        var isHistoryOpen = true
        sync.isHistoryOpen = { isHistoryOpen }
        #expect(await sync.refresh())
        #expect(!sync.isConnected)
        isHistoryOpen = false
        #expect(await sync.refresh())
        #expect(sync.isConnected)
        #expect(sync.message == nil)
    }

    @Test func fetchesChangesThatWereNotAnnounced() async throws {
        let environment = try SyncEnvironment()
        environment.store.add(CapturedContent(text: "text"))
        try await environment.sync.turnOn(limits: month)
        let start = ContinuousClock.now
        await environment.sync.refreshIfDue(now: start)
        let container = environment.database.container

        // Nothing changed.
        await environment.sync.refreshIfDue(now: start + .seconds(301))
        #expect(environment.database.container === container)

        // Another Mac changed something, but the next check is not due yet.
        environment.cloud.version += 1
        await environment.sync.refreshIfDue(now: start + .seconds(400))
        #expect(environment.database.container === container)

        // Reconnecting would invalidate the items on screen.
        environment.sync.isHistoryOpen = { true }
        await environment.sync.refreshIfDue(now: start + .seconds(602))
        #expect(environment.database.container === container)

        await environment.sync.refreshIfDue(now: start + .seconds(617))
        #expect(environment.database.container === container)

        // The changes that had to wait are fetched soon after history closes.
        environment.sync.isHistoryOpen = { false }
        await environment.sync.refreshIfDue(now: start + .seconds(632))
        // A new connection fails while the old one still exists, so it has to wait for the next call.
        #expect(!environment.sync.isConnected)
        #expect(environment.sync.isOn)
        await environment.sync.refreshIfDue(now: start + .seconds(647))
        let newContainer = environment.database.container
        #expect(newContainer !== container)
        #expect(environment.sync.isConnected)
        #expect(try environment.texts() == ["text"])

        // It reconnects only once for each change.
        await environment.sync.refreshIfDue(now: start + .seconds(948))
        #expect(environment.database.container === newContainer)
    }

    @Test func explainsNetworkProblemsAndTriesAgainSoon() async throws {
        let environment = try SyncEnvironment()
        try await environment.sync.turnOn(limits: month)
        let start = ContinuousClock.now
        environment.cloud.isNetworkDown = true
        await environment.sync.refreshIfDue(now: start)
        #expect(environment.sync.message == "Can't reach iCloud. Pastetron will try again automatically.")

        environment.cloud.isNetworkDown = false
        await environment.sync.refreshIfDue(now: start + .seconds(15))
        #expect(environment.sync.message == nil)
    }

    @Test func onlyNetworkProblemsAreReworded() {
        #expect(CloudError.readable(CKError(.networkUnavailable)) is CloudError)
        #expect(CloudError.readable(CKError(.quotaExceeded)) is CKError)
        #expect(CloudError.noConnection.localizedDescription.contains("internet connection"))
    }

    @Test func oldItemsAreDeletedOnlyWithConfirmedLimits() async throws {
        let environment = try SyncEnvironment()
        try await environment.sync.turnOn(limits: HistoryLimits(days: 7, size: 250_000_000))
        // Another Mac raised the limit, which this one does not know yet.
        environment.cloud.state?.limits = month
        environment.store.add(CapturedContent(text: "10 days"), at: .now.addingTimeInterval(-10 * 24 * 3600))
        environment.store.add(CapturedContent(text: "40 days"), at: .now.addingTimeInterval(-40 * 24 * 3600))
        for _ in 0..<200 where try environment.texts().count > 1 {
            environment.store.enforceLimits()
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(try environment.texts() == ["10 days"])

        environment.cloud.isOffline = true
        environment.store.add(CapturedContent(text: "41 days"), at: .now.addingTimeInterval(-41 * 24 * 3600))
        try await Task.sleep(for: .milliseconds(100))
        #expect(try environment.texts() == ["10 days", "41 days"])
    }

    @Test func isUnavailableWithoutICloudAccess() async throws {
        let environment = try SyncEnvironment()
        environment.settings.isSyncOn = true
        let sync = SyncController(
            settings: environment.settings, store: environment.store, database: environment.database, cloud: nil)
        #expect(!sync.isAvailable)
        #expect(!sync.isOn)
        #expect(await !sync.refresh())
        await #expect(throws: CloudError.self) { try await sync.cloudLimits() }
    }
}

@MainActor
struct SyncOfferTests {
    private let small = HistoryLimits(days: 1, size: 250_000_000)
    private let mixed = HistoryLimits(days: 30, size: 250_000_000)

    @Test func preselectsTheLargerLimits() {
        let offer = SyncOffer(
            local: HistoryLimits(days: 90, size: 250_000_000), cloud: HistoryLimits(days: 30, size: 1_000_000_000))
        #expect(offer.chosen == HistoryLimits(days: 90, size: 1_000_000_000))
        #expect(offer.raisesCloudLimits)
        #expect(!offer.lowersCloudLimits)
    }

    @Test func noticesWhenOtherDevicesWillDeleteItems() {
        var offer = SyncOffer(local: small, cloud: mixed)
        #expect(!offer.lowersCloudLimits)
        #expect(!offer.raisesCloudLimits)
        offer.chosen = small
        #expect(offer.lowersCloudLimits)
    }

    @Test func theFirstMacKeepsItsLimits() {
        let offer = SyncOffer(local: small, cloud: nil)
        #expect(offer.chosen == small)
        #expect(!offer.lowersCloudLimits)
        #expect(!offer.raisesCloudLimits)
    }
}
