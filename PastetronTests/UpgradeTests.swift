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

/// The history format of test builds of v0.6.0.
private enum Version060 {
    @Model
    final class ClipboardItem {
        var syncID: String?
        @Attribute(.allowsCloudEncryption) var text: String = ""
        @Attribute(.allowsCloudEncryption) var urlString: String?
        @Attribute(.externalStorage, .allowsCloudEncryption) var rtf: Data?
        @Attribute(.externalStorage, .allowsCloudEncryption) var html: Data?
        @Attribute(.externalStorage, .allowsCloudEncryption) var imageData: Data?
        @Attribute(.allowsCloudEncryption) var imageType: String?
        @Attribute(.allowsCloudEncryption) var size: Int = 0
        @Attribute(.allowsCloudEncryption) var sourceApp: String?
        @Attribute(.allowsCloudEncryption) var copiedAt: Date = Date.distantPast

        init(image: Data) {
            syncID = "id"
            imageData = image
            imageType = "public.png"
            size = image.count
            sourceApp = "com.example.app"
            copiedAt = .now
        }
    }
}

@MainActor
struct UpgradeTests {
    @Test func opensHistoryFromVersion060() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let configuration = ModelConfiguration(url: folder.appending(path: "history.store"), cloudKitDatabase: .none)
        let image = Data(repeating: 1, count: 2_000_000)
        do {
            let old = try ModelContainer(for: Version060.ClipboardItem.self, configurations: configuration)
            old.mainContext.insert(Version060.ClipboardItem(image: image))
            try old.mainContext.save()
        }

        let container = try HistoryDatabase.open(configuration)
        let items = try container.mainContext.fetch(FetchDescriptor<ClipboardItem>())
        #expect(items.map(\.syncID) == ["id"])
        #expect(items.first?.imageData == image)
        #expect(items.first?.sourceApp == "com.example.app")
        #expect(items.first?.needsUpload == true)
        #expect(items.first?.cloudRecord == nil)
    }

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

        let container = try HistoryDatabase.open(configuration)
        let environment = try TestEnvironment()
        _ = HistoryStore(container: container, settings: environment.settings)
        let items = try container.mainContext.fetch(
            FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.copiedAt, order: .reverse)]))
        #expect(items.map(\.text) == ["text", ""])
        #expect(items.map(\.size) == [4, 2_000_000])
        #expect(items.last?.imageData == image)
        #expect(items.allSatisfy { $0.sourceApp == nil })
    }
}
