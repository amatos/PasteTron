import Foundation
import SwiftData
import Testing

@testable import Pastetron

/// The history format of v0.2.0.
private enum Version020 {
    @Model
    final class ClipboardItem {
        var text: String = ""
        var urlString: String?
        @Attribute(.externalStorage) var rtf: Data?
        @Attribute(.externalStorage) var html: Data?
        @Attribute(.externalStorage) var imageData: Data?
        var imageType: String?
        var copiedAt: Date = Date.distantPast

        init(text: String, imageData: Data?, copiedAt: Date) {
            self.text = text
            self.imageData = imageData
            imageType = imageData == nil ? nil : "public.png"
            self.copiedAt = copiedAt
        }
    }
}

@MainActor
struct UpgradeTests {
    @Test func opensHistoryFromVersion020() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let configuration = ModelConfiguration(url: folder.appending(path: "history.store"), cloudKitDatabase: .none)
        let image = Data(repeating: 1, count: 2_000_000)

        do {
            let old = try ModelContainer(for: Version020.ClipboardItem.self, configurations: configuration)
            old.mainContext.insert(Version020.ClipboardItem(text: "text", imageData: nil, copiedAt: .now))
            old.mainContext.insert(Version020.ClipboardItem(text: "", imageData: image, copiedAt: .now - 60))
            try old.mainContext.save()
        }

        let container = try ModelContainer(for: ClipboardItem.self, configurations: configuration)
        let environment = try TestEnvironment()
        _ = HistoryStore(context: container.mainContext, settings: environment.settings)
        let items = try container.mainContext.fetch(
            FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.copiedAt, order: .reverse)]))
        #expect(items.map(\.text) == ["text", ""])
        #expect(items.map(\.size) == [4, 2_000_000])
        #expect(items.last?.imageData == image)
        #expect(items.allSatisfy { $0.sourceApp == nil })
    }
}

struct CloudSchemaTests {
    /// Once a version is released, iCloud does not allow changing this for a property.
    @Test func everythingExceptTheRandomIDIsEncrypted() throws {
        let entity = try #require(Schema([ClipboardItem.self]).entitiesByName["ClipboardItem"])
        let readable = entity.attributes.filter { !$0.options.contains(.allowsCloudEncryption) }.map(\.name)
        #expect(entity.attributes.count == 10)
        #expect(readable == ["syncID"])
    }
}
