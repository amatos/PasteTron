import Foundation
import Testing

@testable import Pastetron

@MainActor
struct HistoryDatabaseTests {
    @Test func historyIsLeftOutOfBackups() throws {
        let mac = try FakeMac()
        #expect(try mac.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
