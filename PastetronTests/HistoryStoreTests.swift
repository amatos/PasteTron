import Foundation
import SwiftData
import Testing

@testable import Pastetron

@MainActor
struct HistoryStoreTests {
    @Test func removesOnlyTheGivenItem() throws {
        let environment = try TestEnvironment()
        environment.store.add(CapturedContent(text: "keep"))
        environment.store.add(CapturedContent(text: "drop"))
        let item = try #require(try environment.items().first { $0.text == "drop" })
        environment.store.remove(item)
        #expect(try environment.items().map(\.text) == ["keep"])
    }

    @Test func removesItemsOlderThan24Hours() throws {
        let environment = try TestEnvironment()
        let now = Date.now
        environment.store.add(CapturedContent(text: "old"), at: now.addingTimeInterval(-24 * 3600 - 1))
        environment.store.add(CapturedContent(text: "recent"), at: now.addingTimeInterval(-24 * 3600 + 1))
        environment.store.enforceLimits(now: now)
        #expect(try environment.items().map(\.text) == ["recent"])
    }

    @Test func keepsItemsLongerAfterOptingIn() throws {
        let environment = try TestEnvironment()
        environment.settings.historyLimits.days = 7
        let now = Date.now
        environment.store.add(CapturedContent(text: "old"), at: now.addingTimeInterval(-7 * 24 * 3600 - 1))
        environment.store.add(CapturedContent(text: "recent"), at: now.addingTimeInterval(-7 * 24 * 3600 + 60))
        environment.store.enforceLimits(now: now)
        #expect(try environment.items().map(\.text) == ["recent"])
    }

    @Test func removesTheOldestItemsOverTheTotalSize() throws {
        let environment = try TestEnvironment()
        environment.settings.historyLimits.size = 10
        let now = Date.now
        environment.store.add(CapturedContent(text: "1"), at: now.addingTimeInterval(-3))
        environment.store.add(CapturedContent(text: "22222"), at: now.addingTimeInterval(-2))
        environment.store.add(CapturedContent(text: "4444"), at: now.addingTimeInterval(-1))
        #expect(try environment.items().count == 3, "Exactly the maximum size still fits")

        environment.store.add(CapturedContent(text: "333"), at: now)
        #expect(try environment.items().map(\.text) == ["333", "4444"])
    }

    @Test func reportsWhatNewLimitsWouldRemoveWithoutRemovingIt() throws {
        let environment = try TestEnvironment()
        environment.settings.historyLimits.days = 30
        environment.store.add(CapturedContent(text: "old"), at: .now.addingTimeInterval(-10 * 24 * 3600))
        environment.store.add(CapturedContent(text: "new"))
        let outside = environment.store.items(outside: HistoryLimits(days: 7, size: 1000))
        #expect(outside.map(\.text) == ["old"])
        #expect(try environment.items().count == 2)
    }

    @Test(arguments: [
        CapturedContent(text: "a"),
        CapturedContent(text: "a", rtf: Data("rtf".utf8)),
        CapturedContent(image: CapturedImage(data: Data("image".utf8), type: "public.png")),
    ])
    func copyingADuplicateMovesItToTheTopAndRestartsItsAge(content: CapturedContent) throws {
        let environment = try TestEnvironment()
        let now = Date.now
        environment.store.add(content, from: "com.example.one", at: now.addingTimeInterval(-23 * 3600))
        environment.store.add(CapturedContent(text: "other"), at: now.addingTimeInterval(-60))
        environment.store.add(content, from: "com.example.two", at: now)
        let items = try environment.items()
        #expect(items.count == 2)
        #expect(items.first?.content == content)
        #expect(items.first?.copiedAt == now)
        #expect(items.first?.sourceApp == "com.example.two")
    }

    @Test func similarContentIsNotADuplicate() throws {
        let environment = try TestEnvironment()
        let contents = [
            CapturedContent(text: "a"),
            CapturedContent(text: "A"),
            CapturedContent(text: "a", rtf: Data("one".utf8)),
            CapturedContent(text: "a", rtf: Data("two".utf8)),
            CapturedContent(text: "a", html: Data("one".utf8)),
            CapturedContent(image: CapturedImage(data: Data("one".utf8), type: "public.png")),
            CapturedContent(image: CapturedImage(data: Data("two".utf8), type: "public.png")),
        ]
        contents.forEach { environment.store.add($0) }
        #expect(try environment.items().count == contents.count)
    }

    @Test func measuresAndMergesItemsFromEarlierVersions() throws {
        let environment = try TestEnvironment()
        let context = environment.container.mainContext
        for _ in 0..<2 {
            let item = ClipboardItem(content: CapturedContent(text: "four"), sourceApp: nil, copiedAt: .now)
            item.size = 0
            context.insert(item)
        }
        try context.save()

        let store = HistoryStore(context: context, settings: environment.settings)
        #expect(try environment.items().map(\.size) == [4, 4])
        store.add(CapturedContent(text: "four"))
        #expect(try environment.items().count == 1)
    }
}
