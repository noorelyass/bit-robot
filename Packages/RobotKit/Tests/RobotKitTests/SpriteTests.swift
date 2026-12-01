import XCTest
@testable import RobotKit

final class SpriteTests: XCTestCase {

    func testAllSpriteArtParses() {
        for part in SpriteArt.all {
            XCTAssertNoThrow(try PixelGrid.parse(part.rows), "sprite part '\(part.name)' is invalid")
        }
    }

    func testParseReportsRaggedRows() {
        XCTAssertThrowsError(try PixelGrid.parse(["OO", "O"])) { error in
            XCTAssertEqual(error as? PixelGrid.ParseError, .ragged(row: 1, expected: 2, actual: 1))
        }
    }

    func testParseReportsUnknownCharacters() {
        XCTAssertThrowsError(try PixelGrid.parse(["OX"])) { error in
            XCTAssertEqual(error as? PixelGrid.ParseError, .unknownCharacter("X", row: 0, column: 1))
        }
    }

    func testMirror() {
        let g = PixelGrid(["OB.", "..A"])
        XCTAssertEqual(g.mirrored(), PixelGrid([".BO", "A.."]))
    }

    func testStampSkipsTransparentPixelsAndCountsClipping() {
        var base = PixelGrid(["BBB", "BBB"])
        let clipped = base.stamp(PixelGrid([".OO"]), x: 1, y: 1)
        XCTAssertEqual(base, PixelGrid(["BBB", "BBO"]))
        XCTAssertEqual(clipped, 1)
    }

    func testRestingBoundsMatchLayoutNotes() {
        // 32 x 32 design (7, 1)...(24, 29), shifted down by 8 rows of headroom.
        XCTAssertEqual(SpriteFrames.restingBounds, PixelGrid.Bounds(minX: 7, minY: 9, maxX: 24, maxY: 37))
    }

    func testRestingPoseIsSymmetric() {
        let g = SpriteFrames.compose(.resting)
        for y in 0..<g.height {
            for x in 0..<g.width {
                XCTAssertEqual(g.isOpaque(x: x, y: y), g.isOpaque(x: g.width - 1 - x, y: y),
                               "silhouette not symmetric at (\(x), \(y))")
            }
        }
    }

    func testNoFrameClipsOffTheCanvas() {
        let poses: [SpriteFrames.Pose] = [
            .stand(bob: 0), .stand(bob: 1),
            .walk(step: 0), .walk(step: 1), .walk(step: 2), .walk(step: 3),
            .sit(bob: 0), .sit(bob: 1),
            .dangle(swing: 0), .dangle(swing: 1),
            .wave(phase: 0), .wave(phase: 1),
            .armsUp(lift: 0), .armsUp(lift: 3), .armsUp(lift: 5),
        ]
        let propSets: [SpriteFrames.Props] = [
            .init(),
            .init(headphones: true, antennaLit: false),
            .init(juiceBox: true, sweat: 1),
            .init(zzz: 0), .init(zzz: 1), .init(zzz: 2),
            .init(sparkles: 0, bigSparkles: true), .init(sparkles: 1, bigSparkles: true),
        ]
        for pose in poses {
            for props in propSets {
                for eyes in SpriteFrames.Eyes.allCases {
                    for look in [(-1, -1), (0, 0), (1, 1)] {
                        let key = SpriteFrames.Key(pose: pose, eyes: eyes, mouth: .grin,
                                                   lookX: look.0, lookY: look.1, props: props)
                        let (_, clipped) = SpriteFrames.composeCounting(key)
                        XCTAssertEqual(clipped, 0, "\(key) clips \(clipped) px")
                    }
                }
            }
        }
    }

    func testEyesStayInsideTheFaceScreen() {
        // Every eye style at every gaze must only touch the screen area (x11..20, y10..15 + headroom).
        let screen = (minX: 11, maxX: 20, minY: 10 + SpriteFrames.headroom, maxY: 15 + SpriteFrames.headroom)
        let blank = SpriteFrames.compose(.init(eyes: .blink, mouth: .tiny))
        for eyes in SpriteFrames.Eyes.allCases {
            for lx in -1...1 {
                for ly in -1...1 {
                    let g = SpriteFrames.compose(.init(eyes: eyes, mouth: .tiny, lookX: lx, lookY: ly))
                    for y in 0..<g.height {
                        for x in 0..<g.width where g[x, y] != blank[x, y] {
                            let inside = x >= screen.minX && x <= screen.maxX && y >= screen.minY && y <= screen.maxY
                            XCTAssertTrue(inside, "\(eyes) look (\(lx),\(ly)) draws outside the screen at (\(x),\(y))")
                        }
                    }
                }
            }
        }
    }

    func testAdaptivePaletteFollowsAppearance() {
        let accent = RGBA(0x007AFF)
        let light = Palette.adaptive(accent: accent, isDark: false)
        let dark = Palette.adaptive(accent: accent, isDark: true)
        XCTAssertNotEqual(light.color(.face), dark.color(.face))
        XCTAssertEqual(light.uiAccent, accent)
        XCTAssertEqual(light.color(.clear).a, 0)
    }

    func testMix() {
        XCTAssertEqual(RGBA.black.mixed(with: .white, amount: 0.5), RGBA(r: 128, g: 128, b: 128))
        XCTAssertEqual(RGBA.black.mixed(with: .white, amount: 2), .white)
    }
}
