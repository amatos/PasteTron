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

    @Test func undoBringsBackOnlyTheLastRemovedItem() throws {
        let environment = try TestEnvironment()
        let date = Date.now.addingTimeInterval(-3600)
        let content = CapturedContent(text: "last", rtf: Data("rtf".utf8))
        environment.store.add(CapturedContent(text: "first"), at: date - 1)
        environment.store.add(content, from: "com.apple.finder", at: date)
        let id = try #require(try environment.items().first?.syncID)
        let source = try environment.items().first?.source
        for text in ["first", "last"] {
            environment.store.remove(try #require(try environment.items().first { $0.text == text }))
        }

        environment.store.undoRemove()
        environment.store.undoRemove()
        let items = try environment.items()
        #expect(items.map(\.content) == [content])
        #expect(items.first?.copiedAt == date)
        #expect(items.first?.source == source)
        #expect(items.first?.syncID != id)
    }

    @Test func undoExpires() async throws {
        let environment = try TestEnvironment()
        let store = HistoryStore(
            container: environment.container, settings: environment.settings, undoLifetime: .milliseconds(10))
        store.add(CapturedContent(text: "secret"))
        store.remove(try #require(try environment.items().first))
        await store.forgetTask?.value
        store.undoRemove()
        #expect(try environment.items().isEmpty)
    }

    @Test(arguments: [-60.0, 60])
    func undoMakesNoDuplicateAndKeepsTheNewestDate(secondsLater: TimeInterval) throws {
        let environment = try TestEnvironment()
        let date = Date.now.addingTimeInterval(-3600)
        environment.store.add(CapturedContent(text: "a"), from: "removed", at: date)
        environment.store.remove(try #require(try environment.items().first))
        environment.store.add(CapturedContent(text: "a"), from: "copied", at: date + secondsLater)
        environment.store.undoRemove()
        let items = try environment.items()
        #expect(items.map(\.copiedAt) == [max(date, date + secondsLater)])
        #expect(items.first?.sourceApp == (secondsLater > 0 ? "copied" : "removed"))
    }

    @Test func undoRespectsTheLimitsAndDoesNotUndoThem() throws {
        let environment = try TestEnvironment()
        environment.settings.historyLimits.days = 30
        environment.store.add(CapturedContent(text: "old"), at: .now.addingTimeInterval(-2 * 24 * 3600))
        environment.store.add(CapturedContent(text: "older"), at: .now.addingTimeInterval(-3 * 24 * 3600))
        environment.store.remove(try #require(try environment.items().first))
        environment.settings.historyLimits.days = 1
        environment.store.enforceLimits()
        environment.store.undoRemove()
        #expect(try environment.items().isEmpty)
    }

    @Test func clearingRemovesEverythingAndCannotBeUndone() throws {
        let environment = try TestEnvironment()
        for text in ["a", "b", "c"] { environment.store.add(CapturedContent(text: text)) }
        environment.store.remove(try #require(try environment.items().first))
        try environment.store.clear()
        environment.store.undoRemove()
        #expect(try environment.items().isEmpty)
        environment.store.add(CapturedContent(text: "new"))
        #expect(try environment.items().map(\.text) == ["new"])
    }

    @Test func deletingEverythingForgetsTheRemovedItem() throws {
        let environment = try TestEnvironment()
        environment.store.add(CapturedContent(text: "a"))
        environment.store.remove(try #require(try environment.items().first))
        try environment.store.removeAll()
        environment.store.undoRemove()
        #expect(try environment.items().isEmpty)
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
        let outside = try environment.store.items(outside: HistoryLimits(days: 7, size: 1000))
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

    @Test func storesTheNameAndColorOfTheLatestSourceApp() throws {
        let environment = try TestEnvironment()
        let finder = try #require(SourceApp.find("com.apple.finder"))
        environment.store.add(CapturedContent(text: "a"), from: "com.apple.finder", at: .now - 60)
        #expect(
            try environment.items().first?.source
                == ItemSource(app: "com.apple.finder", name: "Finder", color: finder.color.hex))
        environment.store.add(CapturedContent(text: "a"), from: "com.example.missing")
        #expect(try environment.items().map(\.source) == [ItemSource(app: "com.example.missing")])
        environment.store.add(CapturedContent(text: "a"))
        #expect(try environment.items().map(\.source) == [nil])
        #expect(try environment.items().first?.sourceAppName == nil)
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
        for content in contents { environment.store.add(content) }
        #expect(try environment.items().count == contents.count)
    }

    @Test(arguments: [0, 1])
    func allMacsKeepTheSameDuplicate(latest: Int) throws {
        let environment = try TestEnvironment()
        let context = environment.container.mainContext
        let now = Date.now
        for (index, id) in ["A", "B"].enumerated() {
            let item = ClipboardItem(
                content: CapturedContent(text: "same"), sourceApp: "app \(id)",
                copiedAt: index == latest ? now : now.addingTimeInterval(-60))
            item.syncID = id
            item.sourceAppName = "Name \(id)"
            item.sourceAppColor = index
            context.insert(item)
        }
        environment.store.add(CapturedContent(text: "SAME"), at: now.addingTimeInterval(-90))
        environment.store.mergeDuplicates()
        let items = try environment.items()
        #expect(items.map(\.text) == ["same", "SAME"])
        #expect(items.first?.syncID == "A")
        #expect(items.first?.copiedAt == now)
        let id = ["A", "B"][latest]
        #expect(items.first?.source == ItemSource(app: "app \(id)", name: "Name \(id)", color: latest))
    }

    @Test func duplicatesDoNotPushOutOtherItemsWhileSyncing() async throws {
        let environment = try TestEnvironment()
        environment.settings.historyLimits.size = 10
        environment.store.confirmLimits = { true }
        let context = environment.container.mainContext
        for seconds in 0..<2 {
            context.insert(
                ClipboardItem(
                    content: CapturedContent(text: "55555"), sourceApp: nil,
                    copiedAt: .now.addingTimeInterval(-Double(seconds))))
        }
        environment.store.add(CapturedContent(text: "old"), at: .now.addingTimeInterval(-60))
        for _ in 0..<200 where try environment.items().count > 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(try environment.items().map(\.text) == ["55555", "old"])
    }
}
