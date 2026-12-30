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
    ]

    @Test(arguments: [
        ("", [0, 1, 2, 3]),
        ("  \n", [0, 1, 2, 3]),
        ("creme BRULEE", [0]),
        (" brûlée ", [0]),
        ("example.com", [1]),
        ("finder", [0, 3]),
        ("find", [0, 3]),
        ("image", [3]),
        ("IMAGE", [3]),
        ("link", [1]),
        ("rich text", [2]),
        ("text", [0]),
        ("tex", []),
        ("missing", []),
    ])
    func findsItems(query: String, expected: [Int]) {
        let matches = HistorySearch(query, installedAppName: { SourceApp.find($0)?.name }).matches(in: items)
        #expect(matches.map(\.id) == expected.map { items[$0].id })
    }

    private static func item(_ content: CapturedContent, from sourceApp: String? = nil) -> ClipboardItem {
        ClipboardItem(content: content, sourceApp: sourceApp, copiedAt: .now)
    }
}
