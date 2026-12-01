import Foundation

public enum HabitFrequency: Equatable, Sendable {
    case daily
    /// N check-ins per Monday-to-Sunday week. Streaks count in weeks.
    case weekly(times: Int)
}

public struct StreakResult: Equatable, Sendable {
    public var current: Int
    public var longest: Int
    /// "day" or "week"
    public var unit: String

    public init(current: Int, longest: Int, unit: String) {
        self.current = current
        self.longest = longest
        self.unit = unit
    }
}

/// Streak math on sets of day keys ("yyyy-MM-dd", logical days).
public enum Streaks {
    public static let milestones = [3, 7, 14, 30, 50, 100]

    public static func compute(_ frequency: HabitFrequency, checkIns: Set<String>, today: String,
                               calendar: Calendar) -> StreakResult {
        switch frequency {
        case .daily:
            return daily(checkIns: checkIns, today: today, calendar: calendar)
        case .weekly(let times):
            return weekly(checkIns: checkIns, timesPerWeek: times, today: today, calendar: calendar)
        }
    }

    /// Current streak counts back from today, or from yesterday if today isn't
    /// checked yet (so the streak doesn't look broken in the morning).
    public static func daily(checkIns: Set<String>, today: String, calendar: Calendar) -> StreakResult {
        var current = 0
        var day = checkIns.contains(today) ? today : DayKey.adding(-1, to: today, calendar: calendar)
        while checkIns.contains(day) {
            current += 1
            day = DayKey.adding(-1, to: day, calendar: calendar)
        }

        var longest = 0
        var run = 0
        var previous: String?
        for key in checkIns.sorted() where key <= today {
            if let p = previous, DayKey.adding(1, to: p, calendar: calendar) == key {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            previous = key
        }
        return StreakResult(current: current, longest: max(longest, current), unit: "day")
    }

    /// A week counts once it has `timesPerWeek` check-ins. The current week only
    /// counts once it's met; until then the streak runs through last week.
    public static func weekly(checkIns: Set<String>, timesPerWeek: Int, today: String,
                              calendar: Calendar) -> StreakResult {
        let target = max(1, timesPerWeek)
        let counts = weekCounts(checkIns: checkIns, upTo: today, calendar: calendar)
        let thisWeek = weekStart(of: today, calendar: calendar)

        var current = 0
        var week = (counts[thisWeek] ?? 0) >= target ? thisWeek : DayKey.adding(-7, to: thisWeek, calendar: calendar)
        while (counts[week] ?? 0) >= target {
            current += 1
            week = DayKey.adding(-7, to: week, calendar: calendar)
        }

        var longest = 0
        var run = 0
        var previous: String?
        for key in counts.keys.sorted() where (counts[key] ?? 0) >= target {
            if let p = previous, DayKey.adding(7, to: p, calendar: calendar) == key {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            previous = key
        }
        return StreakResult(current: current, longest: max(longest, current), unit: "week")
    }

    /// Check-ins per week, keyed by the week's Monday.
    public static func weekCounts(checkIns: Set<String>, upTo today: String, calendar: Calendar) -> [String: Int] {
        var counts: [String: Int] = [:]
        for key in checkIns where key <= today {
            counts[weekStart(of: key, calendar: calendar), default: 0] += 1
        }
        return counts
    }

    /// The Monday of the week containing `key`.
    public static func weekStart(of key: String, calendar: Calendar) -> String {
        guard let date = DayKey.date(key, calendar: calendar) else { return key }
        let weekday = calendar.component(.weekday, from: date) // 1 = Sunday
        let mondayOffset = (weekday + 5) % 7                    // days since Monday
        return DayKey.adding(-mondayOffset, to: key, calendar: calendar)
    }

    /// The milestone crossed when a streak goes from `old` to `new`, if any.
    public static func milestone(old: Int, new: Int) -> Int? {
        milestones.first { old < $0 && new >= $0 }
    }

    /// Grid for a GitHub-style heatmap: `weeks` columns (oldest first), each with
    /// 7 day keys Monday to Sunday. The last column is the current week.
    public static func heatmap(today: String, weeks: Int = 12, calendar: Calendar) -> [[String]] {
        let thisWeek = weekStart(of: today, calendar: calendar)
        return (0..<weeks).reversed().map { back in
            let monday = DayKey.adding(-7 * back, to: thisWeek, calendar: calendar)
            return (0..<7).map { DayKey.adding($0, to: monday, calendar: calendar) }
        }
    }
}

/// Pomodoro sequencing: which break comes after a focus round.
public struct PomodoroPlan: Equatable, Sendable {
    public var focusMinutes: Int
    public var shortBreakMinutes: Int
    public var longBreakMinutes: Int
    public var roundsBeforeLongBreak: Int

    public init(focusMinutes: Int = 25, shortBreakMinutes: Int = 5, longBreakMinutes: Int = 15,
                roundsBeforeLongBreak: Int = 4) {
        self.focusMinutes = focusMinutes
        self.shortBreakMinutes = shortBreakMinutes
        self.longBreakMinutes = longBreakMinutes
        self.roundsBeforeLongBreak = roundsBeforeLongBreak
    }

    /// After finishing focus round number `completedRounds` (1-based), is the break long?
    public func isLongBreak(afterRound completedRounds: Int) -> Bool {
        let n = max(1, roundsBeforeLongBreak)
        return completedRounds > 0 && completedRounds % n == 0
    }

    public func breakMinutes(afterRound completedRounds: Int) -> Int {
        isLongBreak(afterRound: completedRounds) ? longBreakMinutes : shortBreakMinutes
    }
}
