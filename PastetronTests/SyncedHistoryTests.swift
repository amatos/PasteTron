import CloudKit
import Foundation
import SwiftData
import Testing

@testable import Pastetron

/// Two Macs that share a history.
@MainActor
struct SyncedHistoryTests {
    private let cloud = FakeCloud()
    private let one: FakeMac
    private let two: FakeMac
    private let start = Date.now.addingTimeInterval(-3600)

    init() throws {
        one = try FakeMac(cloud: cloud)
        two = try FakeMac(cloud: cloud)
    }

    private func turnOn() async throws {
        let limits = HistoryLimits(days: 30, size: 250_000_000)
        try await one.sync.turnOn(limits: limits)
        try await two.sync.turnOn(limits: limits)
    }

    /// Long enough for everything to arrive everywhere.
    private func syncBoth() async {
        for _ in 0..<3 {
            await one.check()
            await two.check()
        }
    }

    private func setOffline(_ isOffline: Bool) { cloud.isOffline = isOffline }

    /// Changes each time a record is uploaded.
    private var recordVersions: [String: Int] {
        Dictionary(uniqueKeysWithValues: cloud.zones.values.flatMap { $0.records.map { ($0.key, $0.value.version) } })
    }

    /// Both Macs show `texts`, nothing is waiting, and iCloud holds the same content.
    private func expectBoth(_ texts: [String], sourceLocation: SourceLocation = #_sourceLocation) throws {
        for mac in [one, two] {
            let items = try mac.items()
            #expect(items.map(\.text) == texts, sourceLocation: sourceLocation)
            #expect(items.allSatisfy { !$0.needsUpload && $0.cloudRecord != nil }, sourceLocation: sourceLocation)
            let deletions = try mac.store.context.fetch(FetchDescriptor<ItemDeletion>())
            #expect(deletions.allSatisfy { !$0.needsUpload }, sourceLocation: sourceLocation)
        }
        #expect(try one.items().map(\.syncID) == two.items().map(\.syncID), sourceLocation: sourceLocation)
        #expect(cloud.records.compactMap(HistoryRecord.content).count == texts.count, sourceLocation: sourceLocation)
    }

    @Test func mergesTheHistoryOfBothMacs() async throws {
        one.copy("one", at: start)
        one.copy("both", at: start + 1)
        two.copy("both", at: start + 2)
        two.copy("two", at: start + 3)
        try await turnOn()
        await syncBoth()
        try expectBoth(["two", "both", "one"])
        #expect(try one.items().map(\.copiedAt) == [start + 3, start + 2, start])
    }

    @Test func newItemsAndImagesArrive() async throws {
        try await turnOn()
        let image = CapturedContent(
            image: CapturedImage(data: Data(repeating: 7, count: 3_000_000), type: "public.png"))
        one.store.add(image, from: "com.example.app", at: start)
        try await one.waitForUploads()
        await two.check()
        let item = try #require(try two.items().first)
        #expect(item.content == image)
        #expect(item.size == 3_000_000)
        #expect(item.sourceApp == "com.example.app")
        #expect(item.copiedAt == start)
    }

    /// The first image is there before sync is turned on, so it could also be from an earlier version.
    @Test func imagesArriveWithTheirDetails() async throws {
        let first = CapturedContent(image: CapturedImage(data: try image(.png, width: 1000), type: "public.png"))
        one.store.add(first, from: "com.apple.finder", at: start)
        #expect(try one.items().first?.preview == nil)
        try await turnOn()
        try await one.waitForUploads()
        let second = CapturedContent(image: CapturedImage(data: try image(.jpeg, width: 30), type: "public.jpeg"))
        two.store.add(second, from: "com.apple.finder", at: start + 1)
        try await two.waitForUploads()
        await syncBoth()

        // Adding the details must not affect the full image.
        try one.restart()
        try two.restart()
        for mac in [one, two] {
            let items = try mac.items()
            #expect(items.map(\.content) == [second, first])
            #expect(items.map(\.imageWidth) == [30, 1000])
            #expect(items.map(\.imageHeight) == [20, 20])
            #expect(items.allSatisfy { $0.preview != nil && $0.sourceAppName == "Finder" && $0.sourceAppColor != nil })
        }
        #expect(try one.items().map(\.preview) == two.items().map(\.preview))
        #expect(cloud.records.count { HistoryRecord.details(of: $0).preview != nil } == 2)
    }

    @Test func removingAnImageWhileItsPreviewIsMadeUploadsNothing() async throws {
        let history = SyncedHistory(historyID: UUID(), store: one.store)
        one.store.add(CapturedContent(image: CapturedImage(data: try image(.png), type: "public.png")))
        try history.start()
        history.finishFetching()
        let item = try #require(try one.items().first)
        let id = CKRecord.ID(recordName: try #require(item.syncID), zoneID: history.zoneID)
        let preparation = Task { await history.prepareUpload(of: id) }
        await Task.yield()
        one.store.remove(item)
        await preparation.value
        #expect(try one.items().isEmpty)
        #expect(history.record(for: id, folder: .temporaryDirectory) == nil)
    }

    @Test func anItemStaysTheSameObjectWhenOthersArrive() async throws {
        try await turnOn()
        two.copy("selected", at: start)
        let id = try #require(try two.items().first?.persistentModelID)
        one.copy("new", at: start + 1)
        await two.check()
        #expect(try two.texts() == ["new", "selected"])
        #expect(try two.items().last?.persistentModelID == id)
    }

    @Test func removingAnItemRemovesItEverywhere() async throws {
        try await turnOn()
        one.store.add(CapturedContent(text: "secret"), from: "com.apple.finder", at: start)
        await syncBoth()
        try two.remove("secret")
        await syncBoth()
        try expectBoth([])
        #expect(cloud.records.map { $0.allKeys() } == [["deletedAt"]])
    }

    @Test func copiesRemovalsAndLimitsSyncInBothDirections() async throws {
        try await turnOn()
        one.copy("from one", at: start)
        two.copy("from two", at: start + 1)
        await syncBoth()
        try expectBoth(["from two", "from one"])
        try one.remove("from two")
        await syncBoth()
        try expectBoth(["from one"])
        try two.remove("from one")
        await syncBoth()
        try expectBoth([])

        let week = HistoryLimits(days: 7, size: 250_000_000)
        let month = HistoryLimits(days: 30, size: 250_000_000)
        two.copy("ten days", at: .now.addingTimeInterval(-10 * 24 * 3600))
        await syncBoth()
        try await one.sync.changeLimits(to: week)
        await two.check()
        #expect(two.settings.historyLimits == week)
        // The other Mac also removes what the shorter limit leaves out.
        try await waitUntil { try two.texts().isEmpty }
        await syncBoth()
        try expectBoth([])

        try await two.sync.changeLimits(to: month)
        await one.check()
        #expect(one.settings.historyLimits == month)
    }

    /// An open search runs again after each of these, so sync's own saves must not count.
    @Test func onlyVisibleChangesCountForTheSearch() async throws {
        try await turnOn()
        let before = one.store.changeCount
        one.copy("a", at: start)
        #expect(cloud.records.count == 1)
        #expect(one.store.changeCount == before + 1)
        await syncBoth()

        // The only item stays where it is, but gets another source.
        let synced = one.store.changeCount
        two.store.add(CapturedContent(text: "a"), from: "com.apple.finder", at: start + 1)
        await one.check()
        #expect(try one.items().map(\.sourceApp) == ["com.apple.finder"])
        #expect(one.store.changeCount > synced)
    }

    @Test func copyingAgainMovesAnItemUpEverywhere() async throws {
        try await turnOn()
        one.copy("a", at: start)
        one.copy("b", at: start + 1)
        await syncBoth()
        two.copy("a", at: start + 2)
        await syncBoth()
        try expectBoth(["a", "b"])
    }

    @Test func theLatestCopyWins() async throws {
        try await turnOn()
        one.copy("a", at: start)
        await syncBoth()
        setOffline(true)
        one.store.add(CapturedContent(text: "a"), from: "newer", at: start + 20)
        two.store.add(CapturedContent(text: "a"), from: "older", at: start + 10)
        setOffline(false)
        await syncBoth()
        try expectBoth(["a"])
        #expect(try two.items().first?.sourceApp == "newer")
        #expect(try two.items().first?.copiedAt == start + 20)
    }

    @Test(arguments: [true, false])
    func anItemCopiedAgainAfterItWasDeletedStays(isDeletionSentFirst: Bool) async throws {
        try await turnOn()
        one.copy("a", at: start)
        await syncBoth()
        setOffline(true)
        try one.remove("a")
        two.copy("a", at: .now.addingTimeInterval(60))
        setOffline(false)
        for mac in isDeletionSentFirst ? [one, two] : [two, one] { await mac.check() }
        await syncBoth()
        try expectBoth(["a"])
    }

    @Test(arguments: [true, false])
    func anItemDeletedAfterItWasCopiedAgainIsGone(isDeletionSentFirst: Bool) async throws {
        try await turnOn()
        one.copy("a", at: start)
        await syncBoth()
        setOffline(true)
        two.copy("a", at: start + 60)
        try one.remove("a")
        setOffline(false)
        for mac in isDeletionSentFirst ? [one, two] : [two, one] { await mac.check() }
        await syncBoth()
        try expectBoth([])
    }

    @Test func cleaningUpDoesNotRemoveANewerCopy() async throws {
        try await turnOn()
        let old = Date.now.addingTimeInterval(-30 * 24 * 3600 + 1)
        one.copy("old", at: old)
        await syncBoth()
        #expect(try two.texts() == ["old"])
        two.copy("old", at: start)
        setOffline(false)
        // This Mac has not heard of the newer copy when it cleans up.
        one.store.enforceLimits(now: .now.addingTimeInterval(60))
        await syncBoth()
        try expectBoth(["old"])
    }

    @Test func bothMacsMergeTheSameDuplicatesWhileOffline() async throws {
        try await turnOn()
        setOffline(true)
        one.copy("same", at: start)
        two.copy("same", at: start + 1)
        setOffline(false)
        await syncBoth()
        try expectBoth(["same"])
        #expect(try one.items().first?.copiedAt == start + 1)
    }

    @Test func differentChangesMadeOfflineOnBothMacsAreAllMerged() async throws {
        try await turnOn()
        one.copy("a", at: start)
        one.copy("b", at: start + 1)
        one.copy("c", at: start + 2)
        await syncBoth()
        setOffline(true)
        one.copy("from one", at: start + 3)
        two.copy("from two", at: start + 4)
        try one.remove("a")
        try one.remove("c")
        try two.remove("b")
        try two.remove("c")
        setOffline(false)
        await syncBoth()
        try expectBoth(["from two", "from one"])
    }

    @Test func aMacWithUnsentChangesKeepsThemWhenAnotherDeletesHistoryFromICloud() async throws {
        try await turnOn()
        one.copy("a", at: start)
        one.copy("b", at: start + 1)
        await syncBoth()
        setOffline(true)
        two.copy("offline", at: start + 2)
        try two.remove("a")
        setOffline(false)
        try await one.sync.deleteFromCloud()
        await two.check()
        #expect(!two.sync.isOn)
        #expect(two.sync.message?.text.contains("kept its history") == true)
        #expect(try two.texts() == ["offline", "b"])
        #expect(try one.texts() == ["b", "a"])
        #expect(cloud.zones.isEmpty)
    }

    @Test func afterARestartSyncContinuesWhereItWas() async throws {
        try await turnOn()
        one.copy("a", at: start)
        two.copy("b", at: start + 1)
        await syncBoth()
        let ids = try one.items().map(\.syncID)
        let versions = recordVersions
        try one.restart()
        try two.restart()
        #expect(one.sync.isOn && two.sync.isOn)
        await syncBoth()
        // Nothing is merged or uploaded again.
        #expect(try one.items().map(\.syncID) == ids)
        #expect(recordVersions == versions)

        try two.remove("a")
        one.copy("c", at: start + 2)
        await syncBoth()
        try expectBoth(["c", "b"])
    }

    @Test func aMacThatSleptUntilARemovalWasCleanedUpStillLosesTheItem() async throws {
        try await turnOn()
        one.copy("a", at: start)
        one.copy("b", at: start + 1)
        await syncBoth()
        // The other Mac sleeps from here on. This one first receives its own removal, which would otherwise
        // renew the date.
        try one.remove("a")
        await one.check()
        let deletion = try #require(try one.store.context.fetch(FetchDescriptor<ItemDeletion>()).first)
        deletion.date = .now.addingTimeInterval(-31 * 24 * 3600)
        await one.check()
        #expect(cloud.records.count == 1)
        await two.check()
        try expectBoth(["b"])
    }

    @Test func changesMadeBeforeQuittingAreSentLater() async throws {
        try await turnOn()
        one.copy("keep", at: start)
        one.copy("delete", at: start + 1)
        await syncBoth()
        setOffline(true)
        one.copy("new", at: start + 2)
        try one.remove("delete")
        try one.restart()
        setOffline(false)
        await syncBoth()
        try expectBoth(["new", "keep"])
    }

    @Test func losingTheEngineStateLosesNoHistory() async throws {
        try await turnOn()
        one.copy("a", at: start)
        two.copy("b", at: start + 1)
        await syncBoth()
        setOffline(true)
        one.copy("c", at: start + 2)
        let progress = try #require(try one.store.context.fetch(FetchDescriptor<SyncProgress>()).first)
        progress.engineState = nil
        try one.store.context.save()
        try one.restart()
        setOffline(false)
        await syncBoth()
        try expectBoth(["c", "b", "a"])
    }

    @Test func itemsDeletedWhileSyncWasOffStayOnTheOtherMac() async throws {
        one.copy("a", at: start)
        one.copy("b", at: start + 1)
        try await turnOn()
        await syncBoth()
        one.sync.turnOff()
        try one.remove("a")
        try two.remove("b")
        await two.check()
        try await one.sync.turnOn(limits: one.settings.historyLimits)
        await syncBoth()
        try expectBoth(["b", "a"])
    }

    @Test func recordsOfDeletedItemsAreCleanedUp() async throws {
        try await turnOn()
        one.copy("a", at: start)
        try one.remove("a")
        #expect(cloud.records.count == 1)
        await syncBoth()
        let deletion = try #require(try one.store.context.fetch(FetchDescriptor<ItemDeletion>()).first)
        deletion.date = .now.addingTimeInterval(-31 * 24 * 3600)
        await one.check()
        #expect(cloud.records.isEmpty)
        #expect(try one.store.context.fetch(FetchDescriptor<ItemDeletion>()).isEmpty)
    }

    @Test func recordsOfDeletedItemsAreCleanedUpAfterSyncWasOff() async throws {
        try await turnOn()
        one.copy("a", at: start)
        try one.remove("a")
        await syncBoth()
        one.sync.turnOff()
        try await one.sync.turnOn(limits: one.settings.historyLimits)
        await syncBoth()
        #expect(cloud.records.count == 1)
        let deletion = try #require(try one.store.context.fetch(FetchDescriptor<ItemDeletion>()).first)
        deletion.date = .now.addingTimeInterval(-31 * 24 * 3600)
        await one.check()
        #expect(cloud.records.isEmpty)
    }

    @Test func removalsMadeOfflineAreSentAfterSyncWasOff() async throws {
        try await turnOn()
        one.copy("keep", at: start)
        one.copy("secret", at: start + 1)
        await syncBoth()
        #expect(!one.sync.hasUnsentRemovals)
        setOffline(true)
        try one.remove("secret")
        #expect(one.sync.hasUnsentRemovals)
        one.sync.turnOff()
        setOffline(false)
        try one.restart()
        await syncBoth()
        #expect(try two.texts() == ["secret", "keep"])

        try await one.sync.turnOn(limits: one.settings.historyLimits)
        await syncBoth()
        try expectBoth(["keep"])
        #expect(!one.sync.hasUnsentRemovals)
    }

    @Test(arguments: [false, true])
    func anItemCopiedAgainSurvivesARemovalSentAfterSyncWasOff(isSameMac: Bool) async throws {
        try await turnOn()
        one.copy("a", at: start)
        await syncBoth()
        setOffline(true)
        try one.remove("a")
        one.sync.turnOff()
        setOffline(false)
        (isSameMac ? one : two).copy("a", at: .now.addingTimeInterval(60))
        try await one.sync.turnOn(limits: one.settings.historyLimits)
        await syncBoth()
        try expectBoth(["a"])
    }

    /// Decides which text the dialog for turning sync off shows.
    @Test func removalsCountAsUnsentOnlyUntilTheyAreSent() async throws {
        try await turnOn()
        one.copy("a", at: start)
        one.copy("b", at: start + 1)
        await syncBoth()
        try one.remove("b")
        #expect(!one.sync.hasUnsentRemovals)
        setOffline(true)
        try one.remove("a")
        #expect(one.sync.hasUnsentRemovals)
        try one.restart()
        #expect(one.sync.hasUnsentRemovals)
        setOffline(false)
        await one.check()
        #expect(!one.sync.hasUnsentRemovals)
        await two.check()
        try expectBoth([])
    }

    @Test func removalsFromAnotherHistoryAreNotSent() async throws {
        try await turnOn()
        one.copy("a", at: start)
        await syncBoth()
        setOffline(true)
        try one.remove("a")
        one.sync.turnOff()
        setOffline(false)
        try await two.sync.deleteFromCloud()
        try await turnOn()
        #expect(try one.store.context.fetch(FetchDescriptor<ItemDeletion>()).isEmpty)
        await syncBoth()
        try expectBoth(["a"])
    }

    @Test func anItemThatWasNeverUploadedNeedsNoRemoval() async throws {
        try await turnOn()
        setOffline(true)
        one.copy("a", at: start)
        try one.remove("a")
        #expect(!one.sync.hasUnsentRemovals)
    }

    @Test(arguments: [true, false])
    func anItemBroughtBackArrivesOnTheOtherMacAgain(isDeletionSentFirst: Bool) async throws {
        try await turnOn()
        one.store.add(CapturedContent(text: "a"), from: "com.apple.finder", at: start)
        await syncBoth()
        let id = try one.items().first?.syncID
        setOffline(!isDeletionSentFirst)
        try one.remove("a")
        if isDeletionSentFirst {
            await syncBoth()
            try expectBoth([])
        } else {
            #expect(one.sync.hasUnsentRemovals)
        }
        one.store.undoRemove()
        setOffline(false)
        await syncBoth()
        try expectBoth(["a"])
        let item = try #require(try two.items().first)
        #expect(item.syncID != id)
        #expect(item.copiedAt == start)
        #expect(item.sourceApp == "com.apple.finder")
    }

    @Test func anItemBroughtBackMergesWithACopyFromTheOtherMac() async throws {
        try await turnOn()
        one.copy("a", at: start)
        await syncBoth()
        try one.remove("a")
        await syncBoth()
        two.copy("a", at: start + 60)
        one.store.undoRemove()
        await syncBoth()
        try expectBoth(["a"])
        #expect(try one.items().first?.copiedAt == start + 60)
    }

    @Test func clearingOfflineIsSentLaterAndKeepsWhatTheOtherMacAdded() async throws {
        try await turnOn()
        one.copy("a", at: start)
        two.copy("b", at: start + 1)
        await syncBoth()
        setOffline(true)
        try one.store.clear()
        two.copy("from two", at: start + 2)
        #expect(try one.texts().isEmpty)
        #expect(one.sync.hasUnsentRemovals)
        try one.restart()
        setOffline(false)
        await syncBoth()
        try expectBoth(["from two"])
        #expect(one.sync.isOn && two.sync.isOn)

        one.store.undoRemove()
        one.copy("new", at: start + 3)
        await syncBoth()
        try expectBoth(["new", "from two"])
    }

    @Test func aRecordMissingInICloudIsCreatedAgain() async throws {
        let history = SyncedHistory(historyID: UUID(), store: one.store)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        one.copy("a", at: start)
        try history.start()
        #expect(history.pendingChanges().isEmpty, "Nothing is sent before the first fetch")
        history.finishFetching()
        let item = try #require(try one.items().first)
        let id = CKRecord.ID(recordName: try #require(item.syncID), zoneID: history.zoneID)
        #expect(history.pendingChanges() == [.saveRecord(id)])
        history.didUpload(try #require(history.record(for: id, folder: folder)))
        #expect(history.pendingChanges().isEmpty)
        #expect(history.record(for: id, folder: folder) == nil)

        one.copy("a", at: start + 1)
        #expect(HistoryRecord.content(of: try #require(history.record(for: id, folder: folder))) == nil)
        history.forgetRecord(id)
        #expect(HistoryRecord.content(of: try #require(history.record(for: id, folder: folder)))?.text == "a")
    }

    @Test func aChangeDuringAnUploadIsSentAfterwards() throws {
        let history = SyncedHistory(historyID: UUID(), store: one.store)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        one.settings.isSyncOn = true
        one.copy("a", at: start)
        try history.start()
        history.finishFetching()
        let id = CKRecord.ID(recordName: try #require(try one.items().first?.syncID), zoneID: history.zoneID)
        let upload = try #require(history.record(for: id, folder: folder))
        one.copy("a", at: start + 1)
        history.didUpload(upload)
        #expect(history.pendingChanges() == [.saveRecord(id)])

        let second = try #require(history.record(for: id, folder: folder))
        try one.remove("a")
        history.didUpload(second)
        #expect(history.pendingChanges() == [.saveRecord(id)])
        #expect(try HistoryRecord.content(of: #require(history.record(for: id, folder: folder))) == nil)
    }

    @Test func recordsOfOtherHistoriesAreIgnored() throws {
        let history = SyncedHistory(historyID: UUID(), store: one.store)
        try history.start()
        let id = CKRecord.ID(recordName: "id", zoneID: HistoryRecord.zoneID(of: UUID()))
        let item = ClipboardItem(content: CapturedContent(text: "a"), sourceApp: nil, copiedAt: .now)
        history.apply([try HistoryRecord.record(for: item, id: id, folder: URL.temporaryDirectory)])
        #expect(try one.texts().isEmpty)
    }
}
