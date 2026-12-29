import SwiftUI

/// Credits, the licenses of third-party libraries, and the trademark notice.
struct AboutView: View {
    /// The README shows the same text.
    static let trademarkNotice =
        "1Password and all other product names and trademarks mentioned are the property of their respective owners. They are mentioned for identification only. Pastetron is not affiliated with, endorsed by or sponsored by their owners."

    /// Every library the app uses must be listed in this file, with its license.
    static let thirdPartyLicenses = Bundle.main.url(forResource: "ThirdPartyLicenses", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    /// The version and build number, in the format of the standard macOS About panel.
    static func version(from info: [String: Any]?) -> String? {
        guard let version = info?["CFBundleShortVersionString"] as? String,
            let build = info?["CFBundleVersion"] as? String
        else { return nil }
        return "Version \(version) (\(build))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pastetron").font(.title.bold())
                    if let version = Self.version(from: Bundle.main.infoDictionary) {
                        Text(version).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Text("By Alberth Matos")
                    Text("Copyright © 2026 Alberth Matos").foregroundStyle(.secondary)
                }
            }
            if let licenses = Self.thirdPartyLicenses {
                section("Third-Party Software") {
                    ScrollView {
                        Text(licenses)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .frame(height: 180)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
                }
            }
            section("Trademarks") {
                Text(Self.trademarkNotice).textSelection(.enabled)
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
