import AppKit
import SwiftUI

/// The global-hotkey quick-add bar that pops up near the robot from anywhere.
/// Type, press Return, done. Esc or clicking away closes it.
@MainActor
final class QuickAddController: NSObject, NSWindowDelegate {
    static let size = NSSize(width: 400, height: 92)

    var anchorProvider: (() -> (rect: NSRect, screen: NSScreen)?)?
    private let panel = KeyablePanel(size: QuickAddController.size)
    private var host: NSHostingView<AnyView>?
    private let makeView: (@escaping () -> Void) -> AnyView

    /// - Parameter makeView: builds the bar; the closure passed in closes it.
    init(makeView: @escaping (@escaping () -> Void) -> AnyView) {
        self.makeView = makeView
        super.init()
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
    }

    var isOpen: Bool { panel.isVisible }

    func toggle() {
        isOpen ? close() : show()
    }

    func show() {
        // Fresh view each time so the field is empty and focused.
        let view = makeView { [weak self] in self?.close() }
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: Self.size)
        panel.contentView = host
        self.host = host
        position()
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel.orderOut(nil)
        panel.contentView = nil
        host = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    /// Above the robot, or near the top of the main screen if the robot is hidden.
    private func position() {
        let size = Self.size
        if let anchor = anchorProvider?() {
            let area = anchor.screen.visibleFrame.insetBy(dx: 8, dy: 8)
            var x = anchor.rect.midX - size.width / 2
            x = min(max(x, area.minX), area.maxX - size.width)
            var y = anchor.rect.maxY + 60 // leave room for a speech bubble
            if y + size.height > area.maxY { y = anchor.rect.minY - size.height - 12 }
            y = min(max(y, area.minY), area.maxY - size.height)
            panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
        } else if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 120))
        }
    }
}

struct QuickAddBarView: View {
    @Environment(PaletteProvider.self) private var palettes
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                RobotBadge(palette: palettes.palette, size: 18)
                PixelText(text: "quick add", scale: 1.5).foregroundStyle(.secondary)
                Spacer()
                Text("↩ add · esc close").font(.caption2).foregroundStyle(.tertiary)
            }
            QuickAddField(autoFocus: true) { _ in close() }
        }
        .padding(12)
        .frame(width: QuickAddController.size.width, height: QuickAddController.size.height, alignment: .top)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(palettes.palette.uiAccent.color.opacity(0.35)))
        .tint(palettes.palette.uiAccent.color)
    }
}
