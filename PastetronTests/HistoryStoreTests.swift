import Foundation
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
        environment.store.removeExpired(now: now)
        #expect(try environment.items().map(\.text) == ["recent"])
    }
}
