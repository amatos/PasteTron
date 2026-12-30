import SwiftUI

/// Credits and the trademark notice. The Mac app also lists third-party software, which this app has none of.
struct AboutView: View {
    /// The largest one that iOS made from the icon file.
    static let icon: UIImage? = {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let icon = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        return (icon?["CFBundleIconFiles"] as? [String])?.last.flatMap { UIImage(named: $0) }
    }()

    var body: some View {
        List {
            VStack(spacing: 8) {
                if let icon = Self.icon {
                    Image(uiImage: icon)
                        .resizable()
                        .frame(width: 96, height: 96)
                        .clipShape(.rect(cornerRadius: 22, style: .continuous))
                        .accessibilityHidden(true)
                }
                Text("PasteTron").font(.title.bold())
                if let version = AppInfo.version() {
                    Text(version).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Text(AppInfo.author)
                Text(AppInfo.copyright).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            Section("Trademarks") {
                Text(AppInfo.trademarkNotice).font(.callout).textSelection(.enabled)
            }
        }
        .navigationTitle("About PasteTron")
        .navigationBarTitleDisplayMode(.inline)
    }
}
