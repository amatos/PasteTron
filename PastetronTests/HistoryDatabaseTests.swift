import Foundation
import Testing

@testable import Pastetron

@MainActor
struct HistoryDatabaseTests {
    /// Checks the attribute that Time Machine reads. `isExcludedFromBackup` reads back false on the CI runner even
    /// when the attribute is set.
    @Test func historyIsLeftOutOfBackups() throws {
        let mac = try FakeMac()
        #expect(getxattr(mac.folder.path, "com.apple.metadata:com_apple_backup_excludeItem", nil, 0, 0, 0) > 0)
    }
}
