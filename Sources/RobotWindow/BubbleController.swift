import AppKit
import RobotKit

/// The pixel speech bubble above (or below) the robot.
/// It follows the robot as it walks, picks up the palette, auto-dismisses,
/// and runs an optional action when clicked.
@MainActor
final class BubbleController {
    /// Points per bubble pixel. Fixed (not tied to robot size) so text stays readable.
    static let scale: CGFloat = 2

    /// Where the robot is right now: its content rect and screen.
    var anchorProvider: (() -> (rect: NSRect, screen: NSScreen)?)?

    private let palettes: PaletteProvider
    private let panel: FloatingPanel
    private let view: BubbleView

    private var layout: SpeechBubble.Layout?
    private var action: (() -> Void)?
    private var dismissTimer: Timer?
    private var rendered: (tailX: Int, tailUp: Bool, palette: Palette)?
    private(set) var currentText: String?

    var isShowing: Bool { layout != nil }

    init(palettes: PaletteProvider) {
        self.palettes = palettes
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10))
        view = BubbleView(frame: panel.contentLayoutRect)
        panel.contentView = view
        view.onClick = { [weak self] in self?.clicked() }

        observeChanges { [weak self] in
            guard let self else { return }
            _ = self.palettes.palette
            self.rendered = nil
            self.reposition()
        }
    }

    func show(_ text: String, action: (() -> Void)? = nil, duration: TimeInterval? = nil) {
        layout = SpeechBubble.layout(text)
        self.action = action
        currentText = text
        rendered = nil
        reposition()
        guard layout != nil else { return }

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }

        let readingTime = duration ?? min(max(2.5 + Double(text.count) * 0.06, 3.5), 8)
        dismissTimer?.invalidate()
        dismissTimer = Timer.scheduledTimer(withTimeInterval: readingTime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
        Log.ui.debug("bubble shown")
    }

    func dismiss(animated: Bool = true) {
        dismissTimer?.invalidate()
        dismissTimer = nil
        guard layout != nil else { return }
        layout = nil
        action = nil
        currentText = nil
        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.15
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.layout == nil else { return } // a new bubble may have appeared
                    self.panel.orderOut(nil)
                }
            })
        } else {
            panel.orderOut(nil)
        }
    }

    /// Keeps the bubble attached to the robot. Call whenever the robot moves.
    func reposition() {
        guard let layout, let anchor = anchorProvider?() else { return }
        let s = Self.scale
        let w = CGFloat(layout.width) * s
        let h = CGFloat(layout.height) * s
        let area = anchor.screen.visibleFrame.insetBy(dx: 4, dy: 4)

        var x = (anchor.rect.midX - w / 2).rounded()
        x = min(max(x, area.minX), area.maxX - w)
        var y = anchor.rect.maxY + 2
        var tailUp = false
        if y + h > area.maxY {
            // No room above (robot is high up on a side edge): go below.
            y = anchor.rect.minY - h - 2
            tailUp = true
        }

        let tailX = Int(((anchor.rect.midX - x) / s).rounded())
        let palette = palettes.palette
        if rendered == nil || rendered!.tailX != tailX || rendered!.tailUp != tailUp || rendered!.palette != palette {
            let grid = SpeechBubble.render(layout, tailX: tailX, tailUp: tailUp)
            view.show(SpriteRenderer.makeImage(grid, palette: palette))
            rendered = (tailX, tailUp, palette)
        }
        panel.setFrame(NSRect(x: x, y: y.rounded(), width: w, height: h), display: true)
    }

    private func clicked() {
        let action = self.action
        dismiss()
        action?()
    }
}
