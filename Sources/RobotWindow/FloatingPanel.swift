import AppKit

/// The always-on-top transparent window used for the robot and its speech bubbles.
///
/// Why an NSPanel with these settings:
/// - `.nonactivatingPanel`: clicking or dragging the robot does NOT activate
///   this app, so whatever you're typing in keeps keyboard focus.
/// - `.borderless` + clear background + `isOpaque = false`: no title bar,
///   no window chrome, only the sprite's pixels are visible.
/// - `level = .floating`: above normal app windows.
/// - Collection behavior:
///     `.canJoinAllSpaces`    shows on every Space (desktop)
///     `.fullScreenAuxiliary` allowed on top of fullscreen apps
///     `.stationary`          doesn't slide away with Mission Control / Space swipes
///     `.ignoresCycle`        not part of ⌘` window cycling
/// - `hidesOnDeactivate = false`: panels hide when their app deactivates by
///   default, and an agent app is almost never active, so this must be off.
///
/// Click-through on transparent pixels is NOT handled here. macOS only lets
/// a window be fully clickable or fully pass-through, so RobotController flips
/// `ignoresMouseEvents` depending on whether the cursor is over an opaque pixel.
final class FloatingPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isMovable = false          // we move it ourselves so we can snap and remember position
        animationBehavior = .none  // no zoom effect when showing/hiding
        isReleasedWhenClosed = false
    }

    // Never takes keyboard focus. (The task panel in Phase 3 is a separate window that can.)
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
