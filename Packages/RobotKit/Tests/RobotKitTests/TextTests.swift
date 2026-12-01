import XCTest
@testable import RobotKit

final class TextTests: XCTestCase {

    func testEveryGlyphIsRectangular() {
        for (ch, rows) in BitmapFont.art {
            let w = rows.first?.count ?? 0
            XCTAssertGreaterThan(w, 0, "glyph '\(ch)' is empty")
            XCTAssertLessThanOrEqual(rows.count, BitmapFont.glyphHeight, "glyph '\(ch)' too tall")
            for row in rows {
                XCTAssertEqual(row.count, w, "glyph '\(ch)' has ragged rows")
                XCTAssertTrue(row.allSatisfy { $0 == "#" || $0 == "." }, "glyph '\(ch)' has bad characters")
            }
        }
    }

    func testFontCoversLettersDigitsAndCommonPunctuation() {
        let required = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,!?'\":;-+/()%#&*=<>"
        for ch in required {
            XCTAssertTrue(BitmapFont.canRender(ch), "missing glyph '\(ch)'")
        }
    }

    func testNormalizeHandlesTypography() {
        XCTAssertEqual(BitmapFont.normalize("it\u{2019}s caf\u{E9} \u{2014} ok\u{2026}"), "it's cafe - ok...")
        XCTAssertEqual(BitmapFont.normalize("hi \u{1F916}"), "hi ?")
    }

    func testWidth() {
        // "hi" = h(4) + 1 + i(1)
        XCTAssertEqual(BitmapFont.width(of: "hi"), 6)
        XCTAssertEqual(BitmapFont.width(of: ""), 0)
    }

    func testWrapRespectsMaxWidth() {
        let lines = BitmapFont.wrap("this task has been snoozed more than my alarm. just saying", maxWidth: 60)
        XCTAssertGreaterThan(lines.count, 1)
        for line in lines {
            XCTAssertLessThanOrEqual(BitmapFont.width(of: line), 60)
        }
        XCTAssertEqual(lines.joined(separator: " "), "this task has been snoozed more than my alarm. just saying")
    }

    func testWrapBreaksOverlongWords() {
        let lines = BitmapFont.wrap("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", maxWidth: 20)
        XCTAssertGreaterThan(lines.count, 1)
        XCTAssertTrue(lines.allSatisfy { BitmapFont.width(of: $0) <= 20 })
    }

    func testBubbleLayoutAndRender() {
        let layout = SpeechBubble.layout("look at you, actually doing things")
        let grid = SpeechBubble.render(layout, tailX: layout.width / 2, tailUp: false)
        XCTAssertEqual(grid.width, layout.width)
        XCTAssertEqual(grid.height, layout.height)
        // Tail tip is the bottom row, at tailX.
        XCTAssertEqual(grid[layout.width / 2, grid.height - 1], PaletteSlot.outline.rawValue)
        // Corners are transparent.
        XCTAssertEqual(grid[0, 0], 0)

        let up = SpeechBubble.render(layout, tailX: 5, tailUp: true)
        XCTAssertEqual(up[5, 0], PaletteSlot.outline.rawValue)
    }

    func testBubbleTailIsClamped() {
        let layout = SpeechBubble.layout("hi")
        let grid = SpeechBubble.render(layout, tailX: -50, tailUp: false)
        let tip = SpeechBubble.tailRange(for: layout).lowerBound
        XCTAssertEqual(grid[tip, grid.height - 1], PaletteSlot.outline.rawValue)
    }
}
