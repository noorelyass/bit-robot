import XCTest
@testable import RobotKit

final class StreakTests: XCTestCase {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Toronto")!
        return c
    }()

    // Monday Nov 30 2026
    let today = "2026-11-30"

    func days(_ keys: String...) -> Set<String> { Set(keys) }

    func testDailyStreakIncludingToday() {
        let r = Streaks.daily(checkIns: days("2026-11-28", "2026-11-29", "2026-11-30"), today: today, calendar: calendar)
        XCTAssertEqual(r.current, 3)
        XCTAssertEqual(r.longest, 3)
    }

    func testDailyStreakNotBrokenBeforeTodaysCheckIn() {
        let r = Streaks.daily(checkIns: days("2026-11-28", "2026-11-29"), today: today, calendar: calendar)
        XCTAssertEqual(r.current, 2)
    }

    func testDailyStreakBrokenByAGap() {
        let r = Streaks.daily(checkIns: days("2026-11-20", "2026-11-21", "2026-11-22", "2026-11-23", "2026-11-28"),
                              today: today, calendar: calendar)
        XCTAssertEqual(r.current, 0)
        XCTAssertEqual(r.longest, 4)
    }

    func testDailyStreakAcrossMonthAndYearBoundaries() {
        let r = Streaks.daily(checkIns: days("2026-12-30", "2026-12-31", "2027-01-01"), today: "2027-01-01", calendar: calendar)
        XCTAssertEqual(r.current, 3)
    }

    func testDailyStreakAcrossDST() {
        // DST ended Nov 1 2026.
        let r = Streaks.daily(checkIns: days("2026-10-31", "2026-11-01", "2026-11-02"), today: "2026-11-02", calendar: calendar)
        XCTAssertEqual(r.current, 3)
    }

    func testWeekStartIsMonday() {
        XCTAssertEqual(Streaks.weekStart(of: "2026-11-30", calendar: calendar), "2026-11-30") // Monday
        XCTAssertEqual(Streaks.weekStart(of: "2026-12-06", calendar: calendar), "2026-11-30") // Sunday
        XCTAssertEqual(Streaks.weekStart(of: "2026-11-29", calendar: calendar), "2026-11-23")
    }

    func testWeeklyStreak() {
        // 3x per week: weeks of Nov 9, Nov 16, Nov 23 all met; current week (Nov 30) not yet.
        let checkIns = days(
            "2026-11-09", "2026-11-11", "2026-11-13",
            "2026-11-16", "2026-11-17", "2026-11-20",
            "2026-11-23", "2026-11-25", "2026-11-29",
            "2026-11-30"
        )
        let r = Streaks.weekly(checkIns: checkIns, timesPerWeek: 3, today: today, calendar: calendar)
        XCTAssertEqual(r.current, 3)
        XCTAssertEqual(r.longest, 3)
        XCTAssertEqual(r.unit, "week")
    }

    func testWeeklyStreakBrokenByAShortWeek() {
        let checkIns = days("2026-11-16", "2026-11-17", "2026-11-23")
        let r = Streaks.weekly(checkIns: checkIns, timesPerWeek: 2, today: today, calendar: calendar)
        XCTAssertEqual(r.current, 0)
        XCTAssertEqual(r.longest, 1)
    }

    func testMilestones() {
        XCTAssertEqual(Streaks.milestone(old: 6, new: 7), 7)
        XCTAssertNil(Streaks.milestone(old: 7, new: 8))
        XCTAssertEqual(Streaks.milestone(old: 2, new: 3), 3)
        XCTAssertNil(Streaks.milestone(old: 0, new: 1))
    }

    func testHeatmapShape() {
        let grid = Streaks.heatmap(today: today, weeks: 12, calendar: calendar)
        XCTAssertEqual(grid.count, 12)
        XCTAssertTrue(grid.allSatisfy { $0.count == 7 })
        XCTAssertEqual(grid.last?.first, "2026-11-30")
        XCTAssertEqual(grid.last?.last, "2026-12-06")
        XCTAssertEqual(grid.first?.first, "2026-09-14")
    }

    func testPomodoroPlan() {
        let plan = PomodoroPlan()
        XCTAssertFalse(plan.isLongBreak(afterRound: 1))
        XCTAssertFalse(plan.isLongBreak(afterRound: 3))
        XCTAssertTrue(plan.isLongBreak(afterRound: 4))
        XCTAssertTrue(plan.isLongBreak(afterRound: 8))
        XCTAssertEqual(plan.breakMinutes(afterRound: 2), 5)
        XCTAssertEqual(plan.breakMinutes(afterRound: 4), 15)
    }
}
