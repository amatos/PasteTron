import Foundation
import Testing

@testable import Pastetron

@MainActor
struct HistorySearchTests {
    private let items = [
        item(CapturedContent(text: "Crème brûlée"), from: "com.apple.finder"),
        item(CapturedContent(text: "Our site", urlString: "https://example.com/menu"), from: "com.example.missing"),
        item(CapturedContent(text: "bold", rtf: Data("rtf".utf8))),
        item(CapturedContent(image: CapturedImage(data: Data(), type: "public.png")), from: "com.apple.finder"),
        item(CapturedContent(text: "a"), from: "com.example.missing", name: "Störed App"),
        // The name on this Mac counts if the app is installed.
        item(CapturedContent(text: "b"), from: "com.apple.finder", name: "Stored"),
        item(CapturedContent(text: "#F80")),
    ]

    @Test(arguments: [
        ("", [0, 1, 2, 3, 4, 5, 6]),
        ("  \n", [0, 1, 2, 3, 4, 5, 6]),
        ("creme BRULEE", [0]),
        (" brûlée ", [0]),
        ("example.com", [1]),
        ("finder", [0, 3, 5]),
        ("find", [0, 3, 5]),
        ("image", [3]),
        ("IMAGE", [3]),
        ("link", [1]),
        ("rich text", [2]),
        ("text", [0, 4, 5]),
        ("tex", []),
        ("color", [6]),
        ("#f8", [6]),
        ("missing", []),
        ("stored", [4]),
    ])
    func findsItems(query: String, expected: [Int]) {
        let matches = HistorySearch(query, installedAppName: { SourceApp.find($0)?.name }).matches(in: items)
        #expect(matches.map(\.id) == expected.map { items[$0].id })
    }

    @Test(arguments: ItemType.allCases)
    func findsEveryType(type: ItemType) {
        let items = ItemType.allCases.map { Self.item(of: $0) }
        #expect(items.map(\.itemType) == ItemType.allCases)
        let matches = HistorySearch(type.name).matches(in: items)
        #expect(matches.map(\.itemType) == [type])
    }

    /// The switch makes a new type fail to compile until it has an example here.
    private static func item(of type: ItemType) -> ClipboardItem {
        switch type {
        case .image: item(CapturedContent(image: CapturedImage(data: Data(), type: "public.png")))
        case .link: item(CapturedContent(text: "a", urlString: "https://example.com"))
        case .color: item(CapturedContent(text: "#F80"))
        case .richText: item(CapturedContent(text: "b", rtf: Data("rtf".utf8)))
        case .text: item(CapturedContent(text: "c"))
        }
    }

    private static func item(_ content: CapturedContent, from sourceApp: String? = nil, name: String? = nil)
        -> ClipboardItem
    {
        let item = ClipboardItem(content: content, sourceApp: sourceApp, copiedAt: .now)
        item.sourceAppName = name
        return item
    }
}
