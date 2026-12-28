import Foundation
import Observation

enum InterfaceMode: String {
    case sidePanel, window
}

enum PanelEdge: String {
    case left, right
}

@Observable
final class AppSettings {
    /// The built-in macOS password tools.
    static let defaultIgnoredApps = [
        "com.apple.Passwords",
        "com.apple.Passwords.MenuBarExtra",
        "com.apple.keychainaccess",
    ]

    /// How many days history is kept, unless the user opts in to keeping it longer.
    static let defaultHistoryDays = 1
    static let longerHistoryDays = [7, 14, 30, 90, 180, 365]
    /// Total sizes in bytes.
    static let historySizes = [250_000_000, 500_000_000, 1_000_000_000, 2_000_000_000, 5_000_000_000]
    static let defaultHistorySize = 1_000_000_000

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding) }
    }
    var interfaceMode: InterfaceMode {
        didSet { defaults.set(interfaceMode.rawValue, forKey: Key.interfaceMode) }
    }
    var panelEdge: PanelEdge {
        didSet { defaults.set(panelEdge.rawValue, forKey: Key.panelEdge) }
    }
    var historyLimits: HistoryLimits {
        didSet {
            defaults.set(historyLimits.days, forKey: Key.historyDays)
            defaults.set(historyLimits.size, forKey: Key.historySize)
        }
    }
    /// Bundle IDs of apps whose copies are never recorded.
    private(set) var ignoredApps: [String] {
        didSet { defaults.set(ignoredApps, forKey: Key.ignoredApps) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let interfaceMode = "interfaceMode"
        static let panelEdge = "panelEdge"
        static let historyDays = "historyDays"
        static let historySize = "historySize"
        static let ignoredApps = "ignoredApps"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hasCompletedOnboarding = defaults.bool(forKey: Key.hasCompletedOnboarding)
        interfaceMode = defaults.string(forKey: Key.interfaceMode).flatMap(InterfaceMode.init) ?? .sidePanel
        panelEdge = defaults.string(forKey: Key.panelEdge).flatMap(PanelEdge.init) ?? .right
        let days = defaults.integer(forKey: Key.historyDays)
        let size = defaults.integer(forKey: Key.historySize)
        historyLimits = HistoryLimits(
            days: Self.longerHistoryDays.contains(days) ? days : Self.defaultHistoryDays,
            size: Self.historySizes.contains(size) ? size : Self.defaultHistorySize
        )
        ignoredApps = defaults.stringArray(forKey: Key.ignoredApps) ?? Self.defaultIgnoredApps
    }

    func ignoreApp(_ bundleID: String) {
        guard !ignoredApps.contains(bundleID) else { return }
        ignoredApps.append(bundleID)
    }

    func stopIgnoringApp(_ bundleID: String) {
        ignoredApps.removeAll { $0 == bundleID }
    }
}
