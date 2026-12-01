import AppKit
import RobotKit

/// A tiny pixel label + progress bar attached to the robot during focus and breaks.
/// Sits under the robot when there's room, otherwise above its head.
/// Click-through, so it never gets in the way.
@MainActor
final class FocusBadgeController {
    static let scale: CGFloat = 2

    var anchorProvider: (() -> (rect: NSRect, screen: NSScreen)?)?

    private let palettes: PaletteProvider
    private let panel: FloatingPanel
    private let view: PixelView
    private var text: String?
    private var progress: Double = 0
    private var renderedKey: String?
    private var size = NSSize.zero

    init(palettes: PaletteProvider) {
        self.palettes = palettes
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10))
        panel.ignoresMouseEvents = true
        view = PixelView(frame: panel.contentLayoutRect)
        panel.contentView = view
        observeChanges { [weak self] in
            guard let self else { return }
            _ = self.palettes.palette
            self.renderedKey = nil
            self.render()
        }
    }

    /// nil text hides the badge.
    func update(text: String?, progress: Double) {
        self.text = text
        self.progress = progress
        render()
    }

    func hide() {
        text = nil
        panel.orderOut(nil)
    }

    private func render() {
        guard let text else {
            panel.orderOut(nil)
            return
        }
        let label = BitmapFont.normalize(text)
        let textWidth = BitmapFont.width(of: label)
        let width = max(textWidth, 36) + 6
        let barWidth = width - 6
        let filled = Int((Double(barWidth) * progress).rounded())
        let key = "\(label)|\(filled)|\(palettes.palette.id)|\(palettes.palette.uiAccent)"
        if key != renderedKey {
            let height = 3 + BitmapFont.glyphHeight + 2 + 3 + 2
            var g = PixelGrid(width: width, height: height)
            let o = PaletteSlot.outline.rawValue, f = PaletteSlot.face.rawValue
            // Box with clipped corners.
            for y in 0..<height {
                for x in 0..<width {
                    let corner = (x == 0 || x == width - 1) && (y == 0 || y == height - 1)
                    if corner { continue }
                    let border = x == 0 || x == width - 1 || y == 0 || y == height - 1
                    g[x, y] = border ? o : f
                }
            }
            BitmapFont.draw(label, into: &g, x: (width - textWidth) / 2, y: 2, slot: .eye)
            // Progress bar.
            let barY = 2 + BitmapFont.glyphHeight + 1
            for x in 0..<barWidth {
                let filledPixel = x < filled
                for dy in 0..<3 {
                    g[3 + x, barY + dy] = filledPixel ? PaletteSlot.accent.rawValue
                        : (dy == 1 ? PaletteSlot.shade.rawValue : f)
                }
            }
            view.show(SpriteRenderer.makeImage(g, palette: palettes.palette))
            size = NSSize(width: CGFloat(width) * Self.scale, height: CGFloat(height) * Self.scale)
            renderedKey = key
        }
        reposition()
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func reposition() {
        guard text != nil, let anchor = anchorProvider?() else {
            panel.orderOut(nil)
            return
        }
        let area = anchor.screen.visibleFrame
        var x = (anchor.rect.midX - size.width / 2).rounded()
        x = min(max(x, area.minX + 2), area.maxX - size.width - 2)
        var y = anchor.rect.minY - size.height - 2
        if y < area.minY { y = anchor.rect.maxY + 4 }
        panel.setFrame(NSRect(x: x, y: y.rounded(), width: size.width, height: size.height), display: true)
    }
}
