import XCTest
@testable import RobotKit

final class QuickAddParserTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Toronto")!
        return c
    }()

    var parser: QuickAddParser { QuickAddParser(clock: DayClock(resetMinutes: 240, calendar: calendar)) }

    func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    /// Monday, Nov 30 2026, 10:00 AM.
    var now: Date { date(2026, 11, 30, 10, 0) }

    func p(_ s: String, at: Date? = nil) -> QuickAddParser.Result { parser.parse(s, now: at ?? now) }

    func testTheExampleFromTheSpec() {
        let r = p("finish PA3 report tmr 5pm !1 #school")
        XCTAssertEqual(r.title, "finish PA3 report")
        XCTAssertEqual(r.priority, .high)
        XCTAssertEqual(r.tags, ["school"])
        XCTAssertEqual(r.due, date(2026, 12, 1, 17, 0))
        XCTAssertTrue(r.hasTime)
        XCTAssertEqual(r.dayKey, "2026-12-01")
    }

    func testPlainTitle() {
        let r = p("call mom")
        XCTAssertEqual(r.title, "call mom")
        XCTAssertNil(r.due)
        XCTAssertEqual(r.priority, .none)
        XCTAssertFalse(r.hasMetadata)
    }

    func testNumbersInTitlesAreNotTimes() {
        let r = p("read 3 chapters")
        XCTAssertEqual(r.title, "read 3 chapters")
        XCTAssertNil(r.due)
    }

    func testWeekdays() {
        XCTAssertEqual(p("essay fri").due, date(2026, 12, 4))
        XCTAssertFalse(p("essay fri").hasTime)
        XCTAssertEqual(p("essay friday").dayKey, "2026-12-04")
        XCTAssertEqual(p("essay mon").due, date(2026, 11, 30), "same weekday means today")
        XCTAssertEqual(p("essay next fri").due, date(2026, 12, 11))
        XCTAssertEqual(p("essay next mon").due, date(2026, 12, 7))
        XCTAssertEqual(p("essay this fri").due, date(2026, 12, 4))
    }

    func testAmbiguousWeekdayAbbreviations() {
        XCTAssertEqual(p("sat exam prep").title, "sat exam prep")
        XCTAssertNil(p("sat exam prep").due)
        XCTAssertEqual(p("brunch on sat").due, date(2026, 12, 5))
        XCTAssertEqual(p("brunch on sat").title, "brunch")
    }

    func testTimes() {
        XCTAssertEqual(p("standup 9am").due, date(2026, 12, 1, 9, 0), "past time rolls to tomorrow")
        XCTAssertEqual(p("call 5:30pm").due, date(2026, 11, 30, 17, 30))
        XCTAssertEqual(p("meeting 5 pm").due, date(2026, 11, 30, 17, 0))
        XCTAssertEqual(p("meeting 5 pm").title, "meeting")
        XCTAssertEqual(p("sync 17:00").due, date(2026, 11, 30, 17, 0))
        XCTAssertEqual(p("submit at 5").due, date(2026, 11, 30, 17, 0))
        XCTAssertEqual(p("submit at 5").title, "submit")
        XCTAssertEqual(p("lunch noon").due, date(2026, 11, 30, 12, 0))
        XCTAssertEqual(p("gym today 7am").due, date(2026, 11, 30, 7, 0), "explicit today keeps the date")
        XCTAssertEqual(p("12am thing tmr").due, date(2026, 12, 1, 0, 0))
    }

    func testTonight() {
        let r = p("laundry tonight")
        XCTAssertEqual(r.due, date(2026, 11, 30, 20, 0))
        XCTAssertEqual(r.title, "laundry")
    }

    func testExplicitDates() {
        XCTAssertEqual(p("pay rent dec 1").due, date(2026, 12, 1))
        XCTAssertEqual(p("pay rent december 1st").due, date(2026, 12, 1))
        XCTAssertEqual(p("pay rent 1 dec").due, date(2026, 12, 1))
        XCTAssertEqual(p("taxes 1/15").due, date(2027, 1, 15), "past dates go to next year")
        XCTAssertEqual(p("taxes 4/30/2027").due, date(2027, 4, 30))
        XCTAssertEqual(p("dentist 2026-12-15 14:30").due, date(2026, 12, 15, 14, 30))
        XCTAssertEqual(p("dentist 2026-12-15 14:30").title, "dentist")
        XCTAssertNil(p("feb 30 thing").due, "invalid dates are left alone")
    }

    func testRelative() {
        XCTAssertEqual(p("water plants in 3 days").due, date(2026, 12, 3))
        XCTAssertEqual(p("water plants in 3 days").title, "water plants")
        XCTAssertEqual(p("review in 2 weeks").due, date(2026, 12, 14))
        XCTAssertEqual(p("stretch in 2 hours").due, date(2026, 11, 30, 12, 0))
        XCTAssertEqual(p("plan next week").due, date(2026, 12, 7))
    }

    func testPriorityAndTagsAnywhere() {
        let r = p("!2 #work #urgent email bob")
        XCTAssertEqual(r.title, "email bob")
        XCTAssertEqual(r.priority, .medium)
        XCTAssertEqual(r.tags, ["work", "urgent"])
        XCTAssertEqual(p("thing !3").priority, .low)
        XCTAssertEqual(p("a lone # stays").title, "a lone # stays")
    }

    func testLateNightUsesLogicalDay() {
        // 1 AM on Dec 1 is still "Nov 30" logically, so "tmr" means Dec 1.
        let r = p("finish essay tmr", at: date(2026, 12, 1, 1, 0))
        XCTAssertEqual(r.due, date(2026, 12, 1))
    }

    func testOnlyMetadataKeepsInputAsTitle() {
        XCTAssertEqual(p("tmr").title, "tmr")
    }

    // MARK: Task logic

    func testOverdue() {
        let clock = DayClock(resetMinutes: 240, calendar: calendar)
        XCTAssertTrue(TaskTiming.isOverdue(due: date(2026, 11, 30, 9), hasTime: true, now: now, clock: clock))
        XCTAssertFalse(TaskTiming.isOverdue(due: date(2026, 11, 30), hasTime: false, now: now, clock: clock),
                       "all-day today isn't overdue yet")
        XCTAssertTrue(TaskTiming.isOverdue(due: date(2026, 11, 29), hasTime: false, now: now, clock: clock))
        XCTAssertFalse(TaskTiming.isOverdue(due: date(2026, 11, 30), hasTime: false,
                                            now: date(2026, 12, 1, 2), clock: clock),
                       "at 2 AM it's still the same logical day")
    }

    func testRollover() {
        XCTAssertTrue(Rollover.shouldRoll(day: "2026-11-29", isCompleted: false, today: "2026-11-30"))
        XCTAssertFalse(Rollover.shouldRoll(day: "2026-11-29", isCompleted: true, today: "2026-11-30"))
        XCTAssertFalse(Rollover.shouldRoll(day: "2026-11-30", isCompleted: false, today: "2026-11-30"))
        XCTAssertFalse(Rollover.shouldRoll(day: nil, isCompleted: false, today: "2026-11-30"))
    }

    func testOrdering() {
        typealias I = TaskOrdering.Item
        let items = [
            I(priority: .low, isOverdue: false, sortOrder: 0, due: nil),
            I(priority: .none, isOverdue: false, sortOrder: 0, due: nil),
            I(priority: .high, isOverdue: false, sortOrder: 5, due: nil),
            I(priority: .low, isOverdue: true, sortOrder: 9, due: nil),
            I(priority: .high, isOverdue: false, sortOrder: 1, due: nil),
        ]
        let sorted = items.sorted(by: TaskOrdering.areInIncreasingOrder)
        XCTAssertEqual(sorted.map(\.priority), [.low, .high, .high, .low, .none])
        XCTAssertTrue(sorted[0].isOverdue)
        XCTAssertEqual(sorted[1].sortOrder, 1)
    }

    func testInsertionOrderSlotsByDueTime() {
        typealias I = TaskOrdering.Item
        let siblings = [
            I(priority: .high, isOverdue: false, sortOrder: 0, due: date(2026, 11, 30, 9)),
            I(priority: .high, isOverdue: false, sortOrder: 1, due: date(2026, 11, 30, 15)),
            I(priority: .high, isOverdue: false, sortOrder: 2, due: nil),
        ]
        XCTAssertEqual(TaskOrdering.insertionOrder(due: date(2026, 11, 30, 12), among: siblings), 0.5)
        XCTAssertEqual(TaskOrdering.insertionOrder(due: date(2026, 11, 30, 8), among: siblings), -1)
        XCTAssertEqual(TaskOrdering.insertionOrder(due: nil, among: siblings), 3)
        XCTAssertEqual(TaskOrdering.insertionOrder(due: nil, among: []), 0)
    }

    func testDayKeyArithmetic() {
        XCTAssertEqual(DayKey.adding(2, to: "2026-12-30", calendar: calendar), "2027-01-01")
        XCTAssertEqual(DayKey.from(date(2026, 3, 8, 12), calendar: calendar), "2026-03-08")
    }
}
