import Foundation
import SwiftData
import Testing

@testable import Pastetron

@MainActor
struct HistoryDatabaseTests {
    @Test func movesHistoryAsideWithItsLargeData() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = try TestEnvironment().settings
        // Large enough for SwiftData to keep it in a file of its own.
        let rtf = Data(repeating: 1, count: 1_000_000)
        do {
            let container = try HistoryDatabase.open(settings: settings, folder: folder)
            container.mainContext.insert(
                ClipboardItem(content: CapturedContent(text: "text", rtf: rtf), sourceApp: nil, copiedAt: .now))
            try container.mainContext.save()
        }

        try HistoryDatabase.moveAside(settings: settings, folder: folder)

        let contents = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(contents.count == 1)
        let empty = try HistoryDatabase.open(settings: settings, folder: folder)
        #expect(try empty.mainContext.fetchCount(FetchDescriptor<ClipboardItem>()) == 0)
        let movedFile = folder.appending(path: contents[0]).appending(path: settings.historyFile)
        let moved = try HistoryDatabase.open(ModelConfiguration(url: movedFile, cloudKitDatabase: .none))
        #expect(try moved.mainContext.fetch(FetchDescriptor<ClipboardItem>()).first?.rtf == rtf)
    }
}
