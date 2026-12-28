import AppKit
import SwiftData

@testable import Pastetron

extension NSPasteboard.PasteboardType {
    static let concealed = Self("org.nspasteboard.ConcealedType")
    static let transient = Self("org.nspasteboard.TransientType")
}

/// An isolated clipboard, history and settings, so tests never touch the user's own.
@MainActor
final class TestEnvironment {
    let pasteboard = NSPasteboard.withUniqueName()
    let container: ModelContainer
    let store: HistoryStore
    let settings: AppSettings
    var frontmostApp: String? = "com.example.editor"
    var accessBehavior = NSPasteboard.AccessBehavior.alwaysAllow
    private(set) lazy var monitor = ClipboardMonitor(
        settings: settings,
        store: store,
        pasteboard: pasteboard,
        frontmostApp: { [unowned self] in frontmostApp },
        accessBehavior: { [unowned self] in accessBehavior }
    )
    private let suiteName = UUID().uuidString

    init(onboarded: Bool = true) throws {
        container = try ModelContainer(
            for: ClipboardItem.self,
            configurations: ModelConfiguration(UUID().uuidString, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        settings = AppSettings(defaults: UserDefaults(suiteName: suiteName)!)
        store = HistoryStore(context: container.mainContext, settings: settings)
        settings.hasCompletedOnboarding = onboarded
        _ = monitor
    }

    isolated deinit {
        pasteboard.releaseGlobally()
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func items() throws -> [ClipboardItem] {
        try container.mainContext.fetch(FetchDescriptor(sortBy: [SortDescriptor(\.copiedAt, order: .reverse)]))
    }

    func copy(_ values: [NSPasteboard.PasteboardType: String]) {
        let item = NSPasteboardItem()
        for (type, value) in values { item.setString(value, forType: type) }
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }
}
