import Foundation
import Observation
import SwiftData
import Testing

@testable import Pastetron

@MainActor
struct SearchResultsTests {
    @Test func searchesAgainOnlyWhenTheSearchOrHistoryChanges() throws {
        let environment = try TestEnvironment()
        let store = environment.store
        let start = Date.now.addingTimeInterval(-60)
        store.add(CapturedContent(text: "apple pie"), from: "com.example.editor", at: start)
        store.add(CapturedContent(text: "apple tart"), from: "com.example.editor", at: start + 1)
        store.add(CapturedContent(text: "banana"), from: "com.example.editor", at: start + 2)
        // Each search looks up the source apps once.
        var searchCount = 0
        let results = SearchResults(installedAppName: {
            searchCount += 1
            return SourceApp.find($0)?.name
        })
        func matches(_ text: String) throws -> [String] {
            try results.matches(for: text, in: environment.items(), changeCount: store.changeCount).map(\.text)
        }

        #expect(try matches("apple") == ["apple tart", "apple pie"])
        let searches = searchCount
        #expect(try matches("apple") == ["apple tart", "apple pie"])
        #expect(searchCount == searches)

        store.remove(try #require(try environment.items().first { $0.text == "apple tart" }))
        #expect(try matches("apple") == ["apple pie"])

        store.add(CapturedContent(text: "apple crumble"), from: "com.example.editor", at: start + 3)
        #expect(try matches("apple") == ["apple crumble", "apple pie"])

        #expect(try matches("banana") == ["banana"])

        // Copying the top item again from another app changes its source, but not the order.
        #expect(try matches("finder") == [])
        store.add(CapturedContent(text: "apple crumble"), from: "com.apple.finder", at: start + 4)
        #expect(try matches("finder") == ["apple crumble"])
    }

    /// A kept result reads no items, so a view that shows it has to find out about changes from the store.
    @Test func aViewWithAKeptResultNoticesChanges() throws {
        let store = try TestEnvironment().store
        store.add(CapturedContent(text: "apple"), from: "com.example.editor")
        let items = try store.context.fetch(FetchDescriptor<ClipboardItem>())
        let results = SearchResults(installedAppName: { _ in nil })
        _ = results.matches(for: "apple", in: items, changeCount: store.changeCount)

        nonisolated(unsafe) var hasNoticed = false
        withObservationTracking {
            _ = results.matches(for: "apple", in: items, changeCount: store.changeCount)
        } onChange: {
            hasNoticed = true
        }
        store.add(CapturedContent(text: "apple"), from: "com.apple.finder")
        #expect(hasNoticed)
    }
}
