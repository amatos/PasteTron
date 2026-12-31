import SwiftUI

/// The privacy policy that ships with the app, so that it is available offline and matches this version.
struct PrivacyPolicyView: View {
    static let blocks =
        Bundle.main.url(forResource: "POLICY-en", withExtension: "md")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        .map { MarkdownBlock.blocks(in: $0) } ?? []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Self.blocks.indices, id: \.self) { view(for: Self.blocks[$0]) }
                Divider()
                Link("View the latest version online", destination: AppInfo.privacyPolicy)
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
    }

    @ViewBuilder private func view(for block: MarkdownBlock) -> some View {
        switch block.kind {
        case .title: Text(block.text).font(.title.bold()).accessibilityAddTraits(.isHeader)
        case .heading: Text(block.text).font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
        case .paragraph: Text(block.text)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "•").accessibilityHidden(true)
                Text(block.text)
            }
        }
    }
}

/// One line of the policy. `Text` shows bold text and links from Markdown, but not headings or lists.
struct MarkdownBlock: Equatable {
    enum Kind { case title, heading, bullet, paragraph }

    let kind: Kind
    let text: AttributedString

    /// shortcut: only reads what the policy uses, with one line per paragraph. Extend this for other Markdown.
    static func blocks(in markdown: String) -> [MarkdownBlock] {
        markdown.split(whereSeparator: \.isNewline).map { line in
            let prefixes: [(String, Kind)] = [("# ", .title), ("## ", .heading), ("- ", .bullet)]
            let (prefix, kind) = prefixes.first { line.hasPrefix($0.0) } ?? ("", .paragraph)
            let text = String(line.dropFirst(prefix.count))
            return MarkdownBlock(kind: kind, text: (try? AttributedString(markdown: text)) ?? AttributedString(text))
        }
    }
}
