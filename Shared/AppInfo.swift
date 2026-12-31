import Foundation

/// What both apps show about themselves.
enum AppInfo {
    static let author = String(localized: "By Alberth Matos")
    static let copyright = String(localized: "Copyright © 2026 Alberth Matos")

    /// The latest version. The app also contains the one from when it was built.
    static let privacyPolicy = URL(
        string: "https://github.com/amatos/PasteTron/blob/main/PRIVACY_POLICY/POLICY-en.md")!

    /// The README shows the same text.
    static let trademarkNotice = String(
        localized:
            "Other product and company names mentioned in PasteTron may be trademarks of their respective owners. PasteTron is an independent app, with no affiliation with or endorsement from them."
    )

    /// The version and build number, in the format of the standard macOS About panel.
    static func version(from info: [String: Any]? = Bundle.main.infoDictionary) -> String? {
        guard let version = info?["CFBundleShortVersionString"] as? String,
            let build = info?["CFBundleVersion"] as? String
        else { return nil }
        return String(localized: "Version \(version) (\(build))")
    }
}
