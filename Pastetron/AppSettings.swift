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

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding) }
    }
    var interfaceMode: InterfaceMode {
        didSet { defaults.set(interfaceMode.rawValue, forKey: Key.interfaceMode) }
    }
    var panelEdge: PanelEdge {
        didSet { defaults.set(panelEdge.rawValue, forKey: Key.panelEdge) }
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
        static let ignoredApps = "ignoredApps"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hasCompletedOnboarding = defaults.bool(forKey: Key.hasCompletedOnboarding)
        interfaceMode = defaults.string(forKey: Key.interfaceMode).flatMap(InterfaceMode.init) ?? .sidePanel
        panelEdge = defaults.string(forKey: Key.panelEdge).flatMap(PanelEdge.init) ?? .right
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
