import CloudKit
import Foundation
import SwiftData
import Testing

@testable import PastetroniOS

/// The code in `Shared` is tested with the Mac app. This checks that it also works on iOS.
@MainActor
struct SharedCodeTests {
    /// The tests are hosted by the app, so `Bundle.main` is PastetroniOS.app.
    @Test func showsTheStyledName() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "PasteTron")
    }

    @Test func aboutShowsTheIconAndVersion() {
        #expect(AboutView.icon != nil)
        #expect(AppInfo.version() != nil)
    }

    @Test func containsThePrivacyPolicy() {
        #expect(PrivacyPolicyView.blocks.first?.kind == .title)
    }

    @Test func itemsSurviveTheTripThroughARecord() throws {
        let container = try ModelContainer(
            for: ClipboardItem.self, ItemDeletion.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let item = ClipboardItem(content: CapturedContent(text: "text"), sourceApp: nil, copiedAt: .now)
        item.source = ItemSource(app: "com.example.app", name: "Example", color: 0x123456)
        container.mainContext.insert(item)
        try container.mainContext.save()

        let id = CKRecord.ID(recordName: "id", zoneID: HistoryRecord.zoneID(of: UUID()))
        let record = try HistoryRecord.record(for: item, id: id, folder: .temporaryDirectory)
        #expect(HistoryRecord.change(in: record) == .copied(item.copiedAt, source: item.source))
        #expect(HistoryRecord.content(of: record) == item.content)
        #expect(HistoryRecord.details(of: record).size == 4)
    }

    /// Colors sync as text.
    @Test func recognizesColors() {
        let item = ClipboardItem(content: CapturedContent(text: "#FF8800"), sourceApp: nil, copiedAt: .now)
        #expect(item.typeName == "Color")
        #expect(item.colorCode?.color.hex == 0xFF8800)
    }

    /// iOS knows only the names that were synced.
    @Test func searchWorksWithoutInstalledApps() {
        let item = ClipboardItem(content: CapturedContent(text: "Crème"), sourceApp: "com.example.app", copiedAt: .now)
        #expect(HistorySearch("creme").matches(in: [item]) == [item])
        #expect(HistorySearch("example").matches(in: [item]).isEmpty)
    }
}
