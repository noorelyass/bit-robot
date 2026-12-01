import XCTest
@testable import RobotKit

final class DayClockTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Toronto")!
        return c
    }()

    func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    func testLateNightCountsAsPreviousDay() {
        let clock = DayClock(resetMinutes: 4 * 60, calendar: calendar)
        XCTAssertEqual(clock.dayKey(for: date(2026, 11, 30, 1, 30)), "2026-11-29")
        XCTAssertEqual(clock.dayKey(for: date(2026, 11, 30, 3, 59)), "2026-11-29")
        XCTAssertEqual(clock.dayKey(for: date(2026, 11, 30, 4, 0)), "2026-11-30")
        XCTAssertEqual(clock.dayKey(for: date(2026, 11, 30, 23, 59)), "2026-11-30")
    }

    func testDayStartAndNextReset() {
        let clock = DayClock(resetMinutes: 4 * 60, calendar: calendar)
        let t = date(2026, 11, 30, 2, 0)
        XCTAssertEqual(clock.dayStart(for: t), date(2026, 11, 29, 4, 0))
        XCTAssertEqual(clock.nextReset(after: t), date(2026, 11, 30, 4, 0))
    }

    func testMidnightReset() {
        let clock = DayClock(resetMinutes: 0, calendar: calendar)
        XCTAssertEqual(clock.dayKey(for: date(2026, 11, 30, 0, 0)), "2026-11-30")
        XCTAssertEqual(clock.dayKey(for: date(2026, 11, 29, 23, 59)), "2026-11-29")
    }

    func testAcrossDaylightSavingChange() {
        // DST ended Nov 1 2026 in Toronto (2 AM -> 1 AM).
        let clock = DayClock(resetMinutes: 4 * 60, calendar: calendar)
        XCTAssertEqual(clock.dayKey(for: date(2026, 11, 1, 3, 0)), "2026-10-31")
        XCTAssertEqual(clock.dayKey(for: date(2026, 11, 1, 5, 0)), "2026-11-01")
    }

    func testQuietHoursWrapPastMidnight() {
        let quiet = TimeWindow(startMinutes: 23 * 60 + 30, endMinutes: 8 * 60)
        XCTAssertTrue(quiet.contains(minuteOfDay: 23 * 60 + 30))
        XCTAssertTrue(quiet.contains(minuteOfDay: 2 * 60))
        XCTAssertFalse(quiet.contains(minuteOfDay: 8 * 60))
        XCTAssertFalse(quiet.contains(minuteOfDay: 12 * 60))
    }

    func testSameDayWindowAndEmptyWindow() {
        let lunch = TimeWindow(startMinutes: 12 * 60, endMinutes: 13 * 60)
        XCTAssertTrue(lunch.contains(minuteOfDay: 12 * 60 + 30))
        XCTAssertFalse(lunch.contains(minuteOfDay: 13 * 60))
        XCTAssertFalse(TimeWindow(startMinutes: 60, endMinutes: 60).contains(minuteOfDay: 60))
    }
}
