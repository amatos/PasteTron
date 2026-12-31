import AppKit
import SwiftUI

/// Shows history in a panel that slides in from a screen edge. The panel takes keyboard input without
/// activating Pastetron, so the app the user was in stays active.
final class SidePanelController: NSObject, NSWindowDelegate {
    static let width: CGFloat = 340

    /// Runs when the user presses Esc.
    lazy var onCancel: () -> Void = { [unowned self] in close() }

    let panel: NSPanel = SidePanel(
        contentRect: .zero,
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: true
    )

    override init() {
        super.init()
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.delegate = self
    }

    func show(
        _ content: some View, edge: PanelEdge, onShowAbout: @escaping () -> Void,
        onShowSettings: @escaping () -> Void
    ) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? .main else { return }
        let frame = Self.frame(in: screen.visibleFrame, edge: edge)

        let hostingView = NSHostingView(
            rootView: SidePanelView(edge: edge, onShowAbout: onShowAbout, onShowSettings: onShowSettings) { content })
        // The screen decides the panel's size, not its content.
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.setFrame(frame, display: true)
            panel.makeKeyAndOrderFront(nil)
            return
        }

        panel.setFrame(frame.offsetBy(dx: edge == .left ? -Self.width : Self.width, dy: 0), display: true)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = 1
        }
    }

    func close() {
        panel.orderOut(nil)
        panel.contentView = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    static func frame(in area: CGRect, edge: PanelEdge) -> CGRect {
        CGRect(
            x: edge == .left ? area.minX : area.maxX - width,
            y: area.minY,
            width: width,
            height: area.height
        )
    }
}

private final class SidePanel: NSPanel {
    // Borderless windows refuse keyboard input by default.
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        (delegate as? SidePanelController)?.onCancel()
    }
}
