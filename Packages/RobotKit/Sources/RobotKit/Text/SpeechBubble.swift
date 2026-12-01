/// Lays out and draws pixel speech bubbles as palette-indexed grids, so they
/// pick up the active palette like the robot does:
/// outline = border, face = fill, eye = text.
public enum SpeechBubble {
    public static let maxTextWidth = 112
    public static let padX = 4
    public static let padY = 3
    public static let tailHeight = 3
    static let minWidth = 14

    public struct Layout: Equatable, Sendable {
        public let lines: [String]
        public let width: Int
        public let boxHeight: Int
        public var height: Int { boxHeight + SpeechBubble.tailHeight }
    }

    public static func layout(_ text: String, maxTextWidth: Int = maxTextWidth) -> Layout {
        let lines = BitmapFont.wrap(text, maxWidth: maxTextWidth)
        let textWidth = lines.map(BitmapFont.width(of:)).max() ?? 0
        let textHeight = lines.count * BitmapFont.lineHeight - BitmapFont.lineSpacing
        return Layout(
            lines: lines,
            width: max(minWidth, textWidth + 2 * padX + 2),
            boxHeight: textHeight + 2 * padY + 2
        )
    }

    /// The range `tailX` is clamped to (the tail can't sit on a rounded corner).
    public static func tailRange(for layout: Layout) -> ClosedRange<Int> {
        4...(layout.width - 5)
    }

    /// - Parameters:
    ///   - tailX: column the tail points from (toward the robot).
    ///   - tailUp: true when the bubble sits below the robot.
    public static func render(_ layout: Layout, tailX: Int, tailUp: Bool) -> PixelGrid {
        let w = layout.width
        let boxH = layout.boxHeight
        var g = PixelGrid(width: w, height: layout.height)
        let top = tailUp ? tailHeight : 0
        let outline = PaletteSlot.outline.rawValue
        let fill = PaletteSlot.face.rawValue

        // Box with clipped corners.
        for y in 0..<boxH {
            for x in 0..<w {
                let isCorner = (x == 0 || x == w - 1) && (y == 0 || y == boxH - 1)
                if isCorner { continue }
                let isBorder = x == 0 || x == w - 1 || y == 0 || y == boxH - 1
                g[x, top + y] = isBorder ? outline : fill
            }
        }
        // Inner corner pixels make the corners look rounder.
        for (x, y) in [(1, 1), (w - 2, 1), (1, boxH - 2), (w - 2, boxH - 2)] {
            g[x, top + y] = outline
        }

        // Tail: open the border, then narrow to a point.
        let tx = min(max(tailX, tailRange(for: layout).lowerBound), tailRange(for: layout).upperBound)
        let edgeY = tailUp ? top : top + boxH - 1
        let step = tailUp ? -1 : 1
        for x in (tx - 2)...(tx + 2) { g[x, edgeY] = fill }
        g[tx - 3, edgeY] = outline
        g[tx + 3, edgeY] = outline
        let r1 = edgeY + step, r2 = edgeY + 2 * step, r3 = edgeY + 3 * step
        g[tx - 2, r1] = outline; g[tx - 1, r1] = fill; g[tx, r1] = fill; g[tx + 1, r1] = fill; g[tx + 2, r1] = outline
        g[tx - 1, r2] = outline; g[tx, r2] = fill; g[tx + 1, r2] = outline
        g[tx, r3] = outline

        // Text
        for (i, line) in layout.lines.enumerated() {
            BitmapFont.draw(line, into: &g,
                            x: 1 + padX,
                            y: top + 1 + padY + i * BitmapFont.lineHeight,
                            slot: .eye)
        }
        return g
    }
}
