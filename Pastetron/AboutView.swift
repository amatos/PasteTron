import SwiftUI

/// Credits, the licenses of third-party libraries, and the trademark notice.
struct AboutView: View {
    /// Every library the app uses must be listed in one of these files, with its license. Only the free version
    /// has the one for Sparkle.
    static let thirdPartyLicenses = ["ThirdPartyLicenses", "SparkleLicense"]
        .compactMap { Bundle.main.url(forResource: $0, withExtension: "txt") }
        .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
        .joined(separator: "\n\n")

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("PasteTron").font(.title.bold())
                    if let version = AppInfo.version() {
                        Text(version).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Text(AppInfo.author)
                    Text(AppInfo.copyright).foregroundStyle(.secondary)
                }
            }
            if !Self.thirdPartyLicenses.isEmpty {
                section("Third-Party Software") {
                    ScrollView {
                        Text(Self.thirdPartyLicenses)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .frame(height: 180)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
                }
            }
            section("Trademarks") {
                Text(AppInfo.trademarkNotice).textSelection(.enabled)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 440)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            content().font(.callout)
        }
    }
}
