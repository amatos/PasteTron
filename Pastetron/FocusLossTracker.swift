import AppKit

/// Remembers which history window lost keyboard focus because the menu bar icon was pressed. macOS
/// takes focus away before it reports the click, so the click can't see that history was in front.
final class FocusLossTracker {
    private var window: NSWindow?
    private var observer: (any NSObjectProtocol)?

    init(tracks: @escaping @MainActor (NSWindow) -> Bool, isIconPressed: @escaping @MainActor () -> Bool) {
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: nil, queue: nil
        ) { [weak self] notification in
            let window = notification.object as? NSWindow
            MainActor.assumeIsolated {
                guard let window, tracks(window) else { return }
                self?.window = isIconPressed() ? window : nil
            }
        }
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// Runs a click's action with the window that lost focus to it. Each loss counts for one click, and
    /// focus lost because the action itself closes history doesn't count for the next one.
    func handleClick(_ action: (NSWindow?) -> Void) {
        action(window)
        window = nil
    }
}
