import AppKit
import Observation

/// Watches the clipboard and records new copies. macOS sends no notification when the clipboard
/// changes, so the monitor compares its change count at a short interval.
@Observable
final class ClipboardMonitor {
    enum Access {
        /// The user has not finished the first-run explanation.
        case setupNeeded
        case allowed
        /// macOS would ask on every single copy, so recording is paused.
        case asksEveryTime
        case denied
    }

    /// Marks what Universal Clipboard brings from another device. Apple does not document this type.
    static let otherDeviceType = NSPasteboard.PasteboardType("com.apple.is-remote-clipboard")

    private(set) var access = Access.setupNeeded

    @ObservationIgnored private let pasteboard: NSPasteboard
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let store: HistoryStore
    @ObservationIgnored private let frontmostApp: () -> String?
    @ObservationIgnored private let accessBehavior: () -> NSPasteboard.AccessBehavior
    @ObservationIgnored private var lastChangeCount: Int
    @ObservationIgnored private var previousFrontmostApp: String?

    init(
        settings: AppSettings,
        store: HistoryStore,
        pasteboard: NSPasteboard = .general,
        frontmostApp: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
        accessBehavior: (() -> NSPasteboard.AccessBehavior)? = nil
    ) {
        self.settings = settings
        self.store = store
        self.pasteboard = pasteboard
        self.frontmostApp = frontmostApp
        self.accessBehavior = accessBehavior ?? { pasteboard.accessBehavior }
        // What was copied before launch has an unknown source, so it is not recorded.
        lastChangeCount = pasteboard.changeCount
        updateAccess()
    }

    /// Records the clipboard if it changed since the last check.
    func check() {
        updateAccess()
        // The user may have switched apps since the copy, so the previous app counts too.
        let possibleSources = [frontmostApp(), previousFrontmostApp].compactMap(\.self)
        previousFrontmostApp = possibleSources.first

        let changeCount = pasteboard.changeCount
        guard changeCount != lastChangeCount else { return }
        lastChangeCount = changeCount

        guard access == .allowed,
            !possibleSources.contains(where: settings.ignoredApps.contains),
            settings.recordsOtherDevices || pasteboard.types?.contains(Self.otherDeviceType) != true,
            let content = CapturedContent(pasteboard: pasteboard),
            // If the clipboard changed while it was read, the next check handles the new copy.
            pasteboard.changeCount == changeCount
        else { return }
        store.add(content, from: possibleSources.first)
    }

    /// Finishes the first-run explanation. Reading the clipboard makes macOS ask for permission.
    func completeSetup() {
        settings.hasCompletedOnboarding = true
        _ = pasteboard.string(forType: .string)
        lastChangeCount = pasteboard.changeCount
        updateAccess()
    }

    /// Makes a history entry the current clipboard item, without recording it again.
    func copy(_ item: ClipboardItem) {
        item.content.write(to: pasteboard)
        lastChangeCount = pasteboard.changeCount
    }

    private func updateAccess() {
        let current: Access =
            if !settings.hasCompletedOnboarding {
                .setupNeeded
            } else {
                switch accessBehavior() {
                case .ask: .asksEveryTime
                case .alwaysDeny: .denied
                // `default` means macOS has never needed to ask.
                case .default, .alwaysAllow: .allowed
                @unknown default: .allowed
                }
            }
        if access != current { access = current }
    }
}
