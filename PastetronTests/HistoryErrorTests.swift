import CloudKit
import Foundation
import SQLite3
import SwiftData
import Testing

@testable import Pastetron

/// Changes the history file behind the back of the running app, so that reading or saving fails.
@MainActor
struct HistoryErrorTests {
    private let mac: FakeMac

    init() throws { mac = try FakeMac() }

    private func execute(_ sql: String) throws {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        let path = mac.folder.appending(path: HistoryDatabase.fileName).path
        try #require(sqlite3_open(path, &database) == SQLITE_OK)
        try #require(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK)
    }

    private func breakReading() throws { try execute("ALTER TABLE ZCLIPBOARDITEM RENAME TO HIDDEN") }
    private func repairReading() throws { try execute("ALTER TABLE HIDDEN RENAME TO ZCLIPBOARDITEM") }

    @Test func aFailedReadIsReportedUntilTheLimitsWorkAgain() throws {
        mac.settings.historyLimits.days = 30
        mac.copy("old", at: .now.addingTimeInterval(-2 * 24 * 3600))
        mac.settings.historyLimits.days = 1
        try breakReading()
        mac.store.enforceLimits()
        // The system only says that the file couldn't be opened, which tells the user nothing.
        #expect(mac.store.readError == "")
        #expect(throws: (any Error).self) { try mac.store.items(outside: mac.settings.historyLimits) }

        try repairReading()
        #expect(try mac.texts() == ["old"])
        mac.store.enforceLimits()
        #expect(mac.store.readError == nil)
        #expect(try mac.texts().isEmpty)
    }

    /// Reading still works, like on a full disk.
    @Test func aFailedSaveIsReportedAndTriedAgainWithoutDuplicates() throws {
        let start = Date.now
        mac.copy("a", at: start)
        #expect(mac.store.saveError == nil)
        try execute("CREATE TRIGGER fail BEFORE INSERT ON ZCLIPBOARDITEM BEGIN INSERT INTO MISSING VALUES (1); END")
        mac.copy("b", at: start + 1)
        mac.copy("c", at: start + 2)
        mac.store.enforceLimits()
        #expect(mac.store.saveError == "")
        #expect(mac.store.readError == nil)

        try execute("DROP TRIGGER fail")
        mac.store.enforceLimits()
        #expect(mac.store.saveError == nil)
        try mac.restart()
        #expect(try mac.texts() == ["c", "b", "a"])
    }

    @Test func clearingFailsIfHistoryCannotBeRead() throws {
        mac.copy("a")
        try breakReading()
        #expect(throws: (any Error).self) { try mac.store.clear() }
        try repairReading()
        #expect(try mac.texts() == ["a"])
    }

    @Test func clearingThatCannotBeSavedIsReportedAndTriedAgain() throws {
        mac.copy("a")
        try execute("CREATE TRIGGER fail BEFORE DELETE ON ZCLIPBOARDITEM BEGIN INSERT INTO MISSING VALUES (1); END")
        try mac.store.clear()
        #expect(mac.store.saveError != nil)

        try execute("DROP TRIGGER fail")
        mac.store.enforceLimits()
        #expect(mac.store.saveError == nil)
        try mac.restart()
        #expect(try mac.texts().isEmpty)
    }

    @Test func copiesMadeWhileHistoryCannotBeReadAreKeptOnce() throws {
        mac.copy("a", at: .now - 1)
        try breakReading()
        mac.copy("b")
        mac.store.enforceLimits()
        #expect(mac.store.readError != nil)
        #expect(mac.store.saveError != nil)

        try repairReading()
        mac.store.enforceLimits()
        #expect(mac.store.readError == nil)
        #expect(mac.store.saveError == nil)
        try mac.restart()
        #expect(try mac.texts() == ["b", "a"])
    }

    @Test func changesThatCannotBeAppliedAreFetchedAgain() throws {
        mac.copy("a", at: .now - 1)
        let history = SyncedHistory(historyID: UUID(), store: mac.store)
        try history.start()
        history.finishFetching()
        history.engineState = Data("before".utf8)
        let item = try #require(try mac.items().first)
        let id = CKRecord.ID(recordName: try #require(item.syncID), zoneID: history.zoneID)
        let record = try #require(history.record(for: id, folder: mac.folder.appending(path: "Uploads")))

        try breakReading()
        history.apply([record])
        #expect(mac.store.readError != nil)
        try repairReading()
        history.engineState = Data("after".utf8)
        #expect(history.engineState == nil)
        #expect(try mac.texts() == ["a"])
    }

    @Test func anErrorInOtherDataIsNotHiddenByTheLimits() throws {
        mac.copy("a")
        try execute("ALTER TABLE ZITEMDELETION RENAME TO HIDDEN")
        #expect(throws: (any Error).self) { try mac.store.read(FetchDescriptor<ItemDeletion>()) }
        mac.store.enforceLimits()
        #expect(mac.store.readError != nil)

        try execute("ALTER TABLE HIDDEN RENAME TO ZITEMDELETION")
        mac.store.enforceLimits()
        #expect(mac.store.readError == nil)
    }

    /// The user deleted the data in System Settings, so this Mac must not claim that its copy is gone.
    @Test func historyThatCannotBeDeletedIsReported() async throws {
        try await mac.sync.turnOn(limits: mac.settings.historyLimits)
        mac.copy("a")
        try breakReading()
        mac.cloud.accountEvent = .historyDeleted(.byUser)
        await mac.check()
        #expect(!mac.sync.isOn)
        #expect(mac.sync.message?.text.contains("could not read its history") == true)
        try repairReading()
        #expect(try mac.texts() == ["a"])
    }

    @Test func syncStaysOnIfItsProgressCannotBeReadAtLaunch() async throws {
        try await mac.sync.turnOn(limits: mac.settings.historyLimits)
        // Hidden after opening, because opening the file would add a missing table.
        try execute("ALTER TABLE ZSYNCPROGRESS RENAME TO HIDDEN")
        let sync = SyncController(settings: mac.settings, store: mac.store, cloud: mac.cloud)
        #expect(sync.isOn)
        #expect(mac.store.readError != nil)
    }
}
