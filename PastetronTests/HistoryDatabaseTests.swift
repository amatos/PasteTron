import Foundation
import SwiftData
import Testing

@testable import Pastetron

@MainActor
struct HistoryDatabaseTests {
    @Test func movesHistoryAsideWithItsLargeData() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // Large enough for SwiftData to keep it in a file of its own.
        let rtf = Data(repeating: 1, count: 1_000_000)
        do {
            let container = try HistoryDatabase.open(folder: folder)
            container.mainContext.insert(
                ClipboardItem(content: CapturedContent(text: "text", rtf: rtf), sourceApp: nil, copiedAt: .now))
            try container.mainContext.save()
        }

        let damaged = try #require(try HistoryDatabase.moveAside(folder: folder))

        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [damaged.lastPathComponent])
        let empty = try HistoryDatabase.open(folder: folder)
        #expect(try empty.mainContext.fetchCount(FetchDescriptor<ClipboardItem>()) == 0)
        let movedFile = damaged.appending(path: HistoryDatabase.fileName)
        let moved = try HistoryDatabase.open(ModelConfiguration(url: movedFile, cloudKitDatabase: .none))
        #expect(try moved.mainContext.fetch(FetchDescriptor<ClipboardItem>()).first?.rtf == rtf)
    }

    /// A file that isn't a database, as in #111. “Quit” in the alert relies on opening leaving it alone.
    @Test func aFileThatIsNotHistoryFailsToOpenAndIsLeftAlone() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: HistoryDatabase.fileName)
        let text = Data("not a database".utf8)
        try text.write(to: file)

        let error = #expect(throws: (any Error).self) { try HistoryDatabase.open(folder: folder) }

        #expect(HistoryDatabase.reason(for: try #require(error)) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [HistoryDatabase.fileName])
        #expect(try Data(contentsOf: file) == text)
    }

    @Test func onlyReasonsThatHelpTheUserAreShown() {
        let full = CocoaError(.fileWriteOutOfSpace)
        #expect(HistoryDatabase.reason(for: full) == full.localizedDescription)
        #expect(HistoryDatabase.reason(for: CocoaError(.fileWriteNoPermission)) != nil)
        #expect(HistoryDatabase.reason(for: CocoaError(.fileReadUnknown)) == nil)
        #expect(HistoryDatabase.reason(for: NSError(domain: "NSSQLiteErrorDomain", code: 26)) == nil)
    }

    /// “Start with Empty History” in the alert: the damaged parts are kept, and sync can't continue without them.
    @Test func startingOverKeepsTheDamagedFilesAndTurnsSyncOff() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let name = HistoryDatabase.fileName
        let parts = [name, "\(name)-shm", "\(name)-wal", ".default_SUPPORT"]
        for part in parts.dropLast() { try Data(part.utf8).write(to: folder.appending(path: part)) }
        try FileManager.default.createDirectory(
            at: folder.appending(path: ".default_SUPPORT/_EXTERNAL_DATA"), withIntermediateDirectories: true)
        try Data().write(to: folder.appending(path: "Unrelated"))

        let moved = try #require(try HistoryDatabase.moveAside(folder: folder))

        #expect(moved.lastPathComponent.hasPrefix("Damaged History "))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(Set(names) == [moved.lastPathComponent, "Unrelated"])
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: moved.path)) == Set(parts))
        #expect(try Data(contentsOf: moved.appending(path: name)) == Data(name.utf8))
        #expect(FileManager.default.fileExists(atPath: moved.appending(path: ".default_SUPPORT/_EXTERNAL_DATA").path))

        let suiteName = UUID().uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let settings = AppSettings(defaults: UserDefaults(suiteName: suiteName)!)
        settings.isSyncOn = true
        settings.syncedHistoryID = UUID()
        let store = HistoryStore(container: try HistoryDatabase.open(folder: folder), settings: settings)
        let sync = SyncController(settings: settings, store: store, cloud: FakeCloud())
        #expect(!sync.isOn)
        #expect(settings.syncedHistoryID == nil)

        store.add(CapturedContent(text: "new"))
        #expect(store.saveError == nil)
        let reopened = try HistoryDatabase.open(folder: folder)
        #expect(try reopened.mainContext.fetch(FetchDescriptor<ClipboardItem>()).map(\.text) == ["new"])
    }

    /// The alert after “Start with Empty History” must not point to a folder when nothing was moved.
    @Test func nothingToMoveCreatesNoFolder() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data().write(to: folder.appending(path: "Unrelated"))

        #expect(try HistoryDatabase.moveAside(folder: folder) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["Unrelated"])
    }

    /// Terminal uses zsh. The name has spaces, and a quote that a home folder name could have.
    @Test func theDeleteCommandDeletesOnlyTheDamagedFolder() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let damaged = folder.appending(path: "Bob's Mac/Damaged History 2026-05-01T101500Z")
        let sibling = folder.appending(path: "Bob's Mac/Damaged History 2026-05-01T101500Z copy")
        for url in [damaged, sibling] {
            try FileManager.default.createDirectory(
                at: url.appending(path: ".default_SUPPORT"), withIntermediateDirectories: true)
            try Data().write(to: url.appending(path: HistoryDatabase.fileName))
        }

        let command = HistoryDatabase.deleteCommand(for: damaged)

        let path = folder.path(percentEncoded: false)
        #expect(command == #"rm -r '\#(path)/Bob'\''s Mac/Damaged History 2026-05-01T101500Z'"#)
        let zsh = try Process.run(URL(filePath: "/bin/zsh"), arguments: ["-c", command])
        zsh.waitUntilExit()
        #expect(zsh.terminationStatus == 0)
        #expect(!FileManager.default.fileExists(atPath: damaged.path))
        #expect(FileManager.default.fileExists(atPath: sibling.path))
    }

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Checks the attribute that Time Machine reads. `isExcludedFromBackup` reads back false on the CI runner even
    /// when the attribute is set.
    @Test func historyIsLeftOutOfBackups() throws {
        let mac = try FakeMac()
        #expect(getxattr(mac.folder.path, "com.apple.metadata:com_apple_backup_excludeItem", nil, 0, 0, 0) > 0)
    }
}
