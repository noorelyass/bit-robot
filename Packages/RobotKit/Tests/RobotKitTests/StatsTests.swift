import XCTest
@testable import RobotKit

final class StatsTests: XCTestCase {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Toronto")!
        return c
    }()

    func date(_ d: Int, _ h: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h))!
    }

    func testDayStats() {
        let gym = UUID(), read = UUID(), weekly = UUID()
        let input = StatsInput(
            tasks: [
                TaskRecord(title: "a", completedAt: date(30, 10), day: "2026-11-30", rolloverCount: 0),
                TaskRecord(title: "late night", completedAt: date(30, 2), day: "2026-11-29", rolloverCount: 0),
                TaskRecord(title: "open", completedAt: nil, day: "2026-11-30", rolloverCount: 2),
                TaskRecord(title: "deleted", completedAt: date(30, 11), day: "2026-11-30", rolloverCount: 0, isDeleted: true),
            ],
            sessions: [
                SessionRecord(day: "2026-11-30", isFocus: true, seconds: 25 * 60),
                SessionRecord(day: "2026-11-30", isFocus: false, seconds: 5 * 60),
                SessionRecord(day: "2026-11-29", isFocus: true, seconds: 50 * 60),
            ],
            habits: [
                HabitRecord(id: gym, name: "gym", createdDay: "2026-11-01", timesPerWeek: 0),
                HabitRecord(id: read, name: "read", createdDay: "2026-11-01", timesPerWeek: 0),
                HabitRecord(id: weekly, name: "swim", createdDay: "2026-11-01", timesPerWeek: 2),
            ],
            checkIns: [
                CheckInRecord(habitID: gym, day: "2026-11-30"),
                CheckInRecord(habitID: weekly, day: "2026-11-30"),
            ],
            clock: DayClock(resetMinutes: 240, calendar: calendar)
        )
        let s = StatsCalculator.day("2026-11-30", input)
        XCTAssertEqual(s.tasksCompleted, 1)
        XCTAssertEqual(s.tasksPlanned, 2)
        XCTAssertEqual(s.focusMinutes, 25)
        XCTAssertEqual(s.habitsDone, 1)
        XCTAssertEqual(s.habitsTotal, 2)
        XCTAssertEqual(s.habitRate, 0.5)

        // 2 AM on Nov 30 counts toward Nov 29.
        XCTAssertEqual(StatsCalculator.day("2026-11-29", input).tasksCompleted, 1)

        let week = StatsCalculator.week(endingOn: "2026-11-30", input)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.first?.day, "2026-11-24")
        XCTAssertEqual(week.last?.day, "2026-11-30")
    }

    func testMostRolledOver() {
        let tasks = [
            TaskRecord(title: "a", completedAt: nil, day: nil, rolloverCount: 1),
            TaskRecord(title: "b", completedAt: nil, day: nil, rolloverCount: 5),
            TaskRecord(title: "done", completedAt: Date(), day: nil, rolloverCount: 9),
            TaskRecord(title: "never", completedAt: nil, day: nil, rolloverCount: 0),
        ]
        XCTAssertEqual(StatsCalculator.mostRolledOver(tasks).map(\.title), ["b", "a"])
    }

    func testRecaps() {
        let day = DayStats(day: "2026-11-30", tasksCompleted: 3, tasksPlanned: 5, focusMinutes: 50, habitsDone: 1, habitsTotal: 2)
        let r = RecapBuilder.daily(day, completedTitles: ["x", "y"], openTitles: ["z"], streaks: [("gym", 7), ("read", 1)])
        XCTAssertEqual(r.stats.first?.value, "3 of 5")
        XCTAssertEqual(r.wins, ["x", "y", "gym streak: 7"])
        XCTAssertEqual(r.rollingOver, ["z"])
        XCTAssertTrue(r.plainText.contains("focus: 50 min"))

        let w = RecapBuilder.weekly([day], mostRolled: [TaskRecord(title: "taxes", completedAt: nil, day: nil, rolloverCount: 4)])
        XCTAssertEqual(w.stats.map(\.value), ["3", "50 min", "50%"])
        XCTAssertEqual(w.rollingOver, ["taxes (4×)"])
    }

    func testCSVEscaping() {
        XCTAssertEqual(CSV.row(["plain", "a,b", "say \"hi\"", "line\nbreak"]),
                       "plain,\"a,b\",\"say \"\"hi\"\"\",\"line\nbreak\"")
    }
}
