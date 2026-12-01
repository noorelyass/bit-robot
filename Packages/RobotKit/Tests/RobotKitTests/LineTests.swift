import XCTest
@testable import RobotKit

final class LineTests: XCTestCase {
    let sample: [String: String] = [
        "name": "Bit", "task": "finish PA3 report", "habit": "gym", "event": "standup",
        "n": "7", "minutes": "10",
    ]

    func testBundledLibraryHasEveryTrigger() {
        let lib = LineLibrary.bundled
        for trigger in LineTrigger.allCases {
            let tiers = lib.tiers[trigger]
            XCTAssertNotNil(tiers, "lines.json is missing '\(trigger.rawValue)'")
            XCTAssertGreaterThanOrEqual(tiers?.sweet.count ?? 0, 2, "\(trigger.rawValue).sweet")
            XCTAssertGreaterThanOrEqual(tiers?.sassy.count ?? 0, 2, "\(trigger.rawValue).sassy")
            XCTAssertGreaterThanOrEqual(tiers?.extra.count ?? 0, 2, "\(trigger.rawValue).extra")
        }
    }

    /// The style rules from the personality spec.
    func testLinesFollowTheStyleRules() {
        for (trigger, tiers) in LineLibrary.bundled.tiers {
            for line in tiers.all {
                let filled = LinePicker.fill(line, with: sample)
                XCTAssertFalse(line.contains("\u{2014}") || line.contains("\u{2013}"), "dash in '\(line)'")
                XCTAssertFalse(line.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "emoji in '\(line)'")
                XCTAssertTrue(LinePicker.placeholders(in: line).isSubset(of: Set(sample.keys)),
                              "unknown placeholder in \(trigger.rawValue): '\(line)'")
                XCTAssertLessThanOrEqual(filled.count, 90, "too long: '\(filled)'")
                for ch in filled {
                    XCTAssertTrue(BitmapFont.canRender(ch), "font can't draw '\(ch)' in '\(line)'")
                }
                XCTAssertEqual(line.first.map { String($0) }, line.first.map { String($0).lowercased() },
                               "should start lowercase: '\(line)'")
            }
        }
    }

    func testSassLevelsPickFromTheRightTiers() {
        let tiers = LineTiers(sweet: ["s"], sassy: ["m"], extra: ["x"])
        XCTAssertEqual(tiers.lines(forSass: 0), ["s"])
        XCTAssertEqual(tiers.lines(forSass: 1), ["s", "m"])
        XCTAssertEqual(tiers.lines(forSass: 2), ["m", "x"])
    }

    func testNoRepeatsWithinADay() {
        let lib = LineLibrary(tiers: [.taskDone: LineTiers(sweet: ["a", "b", "c"], sassy: [], extra: [])])
        var picker = LinePicker(library: lib)
        var seen = Set<String>()
        for _ in 0..<3 {
            seen.insert(picker.pick(.taskDone, sass: 0, dayKey: "2026-11-30")!)
        }
        XCTAssertEqual(seen, ["a", "b", "c"])
        // Exhausted: repeats are allowed rather than going silent.
        XCTAssertNotNil(picker.pick(.taskDone, sass: 0, dayKey: "2026-11-30"))
        // New day resets the history.
        _ = picker.pick(.taskDone, sass: 0, dayKey: "2026-12-01")
        XCTAssertEqual(picker.history.dayKey, "2026-12-01")
        XCTAssertEqual(picker.history.used.count, 1)
    }

    func testPlaceholdersAreFilledOrLineIsSkipped() {
        let lib = LineLibrary(tiers: [.taskDone: LineTiers(sweet: ["bye {task}", "nice"], sassy: [], extra: [])])
        var picker = LinePicker(library: lib)
        // Without a task in context, only "nice" qualifies.
        for _ in 0..<5 { XCTAssertEqual(picker.pick(.taskDone, sass: 0, dayKey: "d"), "nice") }
        var picker2 = LinePicker(library: lib)
        let results = Set((0..<2).compactMap { _ in picker2.pick(.taskDone, sass: 0, dayKey: "d", context: ["task": "laundry"]) })
        XCTAssertEqual(results, ["bye laundry", "nice"])
    }

    func testPlaceholderParsing() {
        XCTAssertEqual(LinePicker.placeholders(in: "{n} days of {habit}"), ["n", "habit"])
        XCTAssertEqual(LinePicker.placeholders(in: "no braces"), [])
    }
}
