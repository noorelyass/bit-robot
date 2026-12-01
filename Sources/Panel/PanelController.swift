import AppKit
import SwiftUI
import Observation

enum PanelTab: String, CaseIterable, Identifiable {
    case today, focus, habits, stats, chat
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .today: return "checklist"
        case .focus: return "timer"
        case .habits: return "flame"
        case .stats: return "chart.bar"
        case .chat: return "bubble.left"
        }
    }
}

@MainActor
@Observable
final class PanelState {
    var tab: PanelTab = .today
    var isOpen = false
    /// Things like the daily recap card show as an overlay on top of the tabs.
    var overlay: PanelOverlay?
}

enum PanelOverlay: Equatable {
    case dailyRecap
    case weeklyRecap
    case planDay
}

/// A panel that can take keyboard focus without activating the app.
/// `.nonactivatingPanel` lets it become key (so text fields work) while whatever
/// app you were in stays the active app.
final class KeyablePanel: NSPanel {
    var onCancel: (() -> Void)?

    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        isMovable = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// The main panel next to the robot. Closes with Esc or when you click elsewhere.
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    static let size = NSSize(width: 360, height: 520)

    let state: PanelState
    var anchorProvider: (() -> (rect: NSRect, screen: NSScreen)?)?
    var onOpenChange: ((Bool) -> Void)?

    private let panel = KeyablePanel(size: PanelController.size)
    private var lastAutoClose = Date.distantPast

    var isOpen: Bool { state.isOpen }

    init(state: PanelState, rootView: some View) {
        self.state = state
        super.init()
        let host = NSHostingView(rootView: rootView)
        host.frame = NSRect(origin: .zero, size: Self.size)
        panel.contentView = host
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
    }

    func toggle() {
        if isOpen {
            close()
        } else if Date().timeIntervalSince(lastAutoClose) > 0.35 {
            // (Clicking the robot while the panel is open first closes it via
            // resign-key; don't immediately reopen it on the same click.)
            show()
        }
    }

    func show(tab: PanelTab? = nil, overlay: PanelOverlay? = nil) {
        if let tab { state.tab = tab }
        if let overlay { state.overlay = overlay }
        position()
        panel.makeKeyAndOrderFront(nil)
        if !state.isOpen {
            state.isOpen = true
            onOpenChange?(true)
        }
    }

    func close() {
        guard state.isOpen else { return }
        panel.orderOut(nil)
        state.isOpen = false
        state.overlay = nil
        onOpenChange?(false)
    }

    /// Next to the robot, on whichever side has more room, bottom-aligned with it.
    func position() {
        guard let anchor = anchorProvider?() else {
            panel.center()
            return
        }
        let area = anchor.screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let size = Self.size
        let roomRight = area.maxX - anchor.rect.maxX
        let roomLeft = anchor.rect.minX - area.minX
        var x = roomRight >= roomLeft ? anchor.rect.maxX + 12 : anchor.rect.minX - 12 - size.width
        x = min(max(x, area.minX), area.maxX - size.width)
        var y = anchor.rect.minY
        y = min(max(y, area.minY), area.maxY - size.height)
        panel.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height), display: true)
    }

    // Clicking anywhere else (another app, the desktop) closes the panel.
    func windowDidResignKey(_ notification: Notification) {
        guard state.isOpen else { return }
        // Don't close for our own sheets/popovers/menus that take key briefly.
        if let key = NSApp.keyWindow, key.parent == panel || key.sheetParent == panel { return }
        lastAutoClose = Date()
        close()
    }
}
