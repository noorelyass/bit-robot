import Foundation

// Plain records so stats can be computed (and tested) without SwiftData.

public struct TaskRecord: Equatable, Sendable {
    public var title: String
    public var completedAt: Date?
    public var day: String?
    public var rolloverCount: Int
    public var isDeleted: Bool

    public init(title: String, completedAt: Date?, day: String?, rolloverCount: Int, isDeleted: Bool = false) {
        self.title = title
        self.completedAt = completedAt
        self.day = day
        self.rolloverCount = rolloverCount
        self.isDeleted = isDeleted
    }
}

public struct SessionRecord: Equatable, Sendable {
    public var day: String
    public var isFocus: Bool
    public var seconds: Double

    public init(day: String, isFocus: Bool, seconds: Double) {
        self.day = day
        self.isFocus = isFocus
        self.seconds = seconds
    }
}

public struct HabitRecord: Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var createdDay: String
    public var timesPerWeek: Int

    public init(id: UUID, name: String, createdDay: String, timesPerWeek: Int) {
        self.id = id
        self.name = name
        self.createdDay = createdDay
        self.timesPerWeek = timesPerWeek
    }
}

public struct CheckInRecord: Equatable, Sendable {
    public var habitID: UUID
    public var day: String

    public init(habitID: UUID, day: String) {
        self.habitID = habitID
        self.day = day
    }
}

public struct DayStats: Equatable, Sendable, Identifiable {
    public var id: String { day }
    public var day: String
    public var tasksCompleted: Int
    /// Completed that day plus still-open tasks planned for it.
    public var tasksPlanned: Int
    public var focusMinutes: Int
    /// Daily habits checked in / daily habits that existed that day.
    public var habitsDone: Int
    public var habitsTotal: Int

    public var habitRate: Double { habitsTotal == 0 ? 0 : Double(habitsDone) / Double(habitsTotal) }
}

public struct StatsInput: Sendable {
    public var tasks: [TaskRecord]
    public var sessions: [SessionRecord]
    public var habits: [HabitRecord]
    public var checkIns: [CheckInRecord]
    public var clock: DayClock

    public init(tasks: [TaskRecord], sessions: [SessionRecord], habits: [HabitRecord],
                checkIns: [CheckInRecord], clock: DayClock) {
        self.tasks = tasks
        self.sessions = sessions
        self.habits = habits
        self.checkIns = checkIns
        self.clock = clock
    }
}

public enum StatsCalculator {
    public static func day(_ day: String, _ input: StatsInput) -> DayStats {
        let live = input.tasks.filter { !$0.isDeleted }
        let completed = live.filter { t in
            guard let c = t.completedAt else { return false }
            return input.clock.dayKey(for: c) == day
        }.count
        let openPlanned = live.filter { $0.completedAt == nil && $0.day == day }.count
        let focusSeconds = input.sessions.filter { $0.day == day && $0.isFocus }.reduce(0) { $0 + $1.seconds }

        let daily = input.habits.filter { $0.timesPerWeek == 0 && $0.createdDay <= day }
        let dailyIDs = Set(daily.map(\.id))
        let done = Set(input.checkIns.filter { $0.day == day && dailyIDs.contains($0.habitID) }.map(\.habitID)).count

        return DayStats(day: day, tasksCompleted: completed, tasksPlanned: completed + openPlanned,
                        focusMinutes: Int(focusSeconds / 60), habitsDone: done, habitsTotal: daily.count)
    }

    /// The 7 days ending on `today`, oldest first.
    public static func week(endingOn today: String, _ input: StatsInput) -> [DayStats] {
        (0..<7).reversed().map { back in
            day(DayKey.adding(-back, to: today, calendar: input.clock.calendar), input)
        }
    }

    /// Open tasks that keep slipping, most rolled-over first.
    public static func mostRolledOver(_ tasks: [TaskRecord], limit: Int = 5) -> [TaskRecord] {
        tasks.filter { !$0.isDeleted && $0.completedAt == nil && $0.rolloverCount > 0 }
            .sorted { $0.rolloverCount > $1.rolloverCount }
            .prefix(limit)
            .map { $0 }
    }
}

// MARK: - Recaps

public struct Recap: Equatable, Sendable {
    public enum Kind: Sendable { case daily, weekly }

    public struct Stat: Equatable, Sendable, Identifiable {
        public var id: String { label }
        public var label: String
        public var value: String
    }

    public var kind: Kind
    public var title: String
    public var stats: [Stat]
    public var wins: [String]
    public var rollingOver: [String]

    /// A compact plain-text version (used as context for the AI recap and for logs).
    public var plainText: String {
        var lines = [title]
        lines += stats.map { "\($0.label): \($0.value)" }
        if !wins.isEmpty { lines.append("wins: " + wins.joined(separator: "; ")) }
        if !rollingOver.isEmpty { lines.append("rolling over: " + rollingOver.joined(separator: "; ")) }
        return lines.joined(separator: "\n")
    }
}

public enum RecapBuilder {
    public static func daily(_ stats: DayStats, completedTitles: [String], openTitles: [String],
                             streaks: [(name: String, days: Int)]) -> Recap {
        var wins = Array(completedTitles.prefix(5))
        for s in streaks where s.days >= 3 {
            wins.append("\(s.name) streak: \(s.days)")
        }
        return Recap(
            kind: .daily,
            title: "today's recap",
            stats: [
                .init(label: "tasks done", value: "\(stats.tasksCompleted) of \(stats.tasksPlanned)"),
                .init(label: "focus", value: "\(stats.focusMinutes) min"),
                .init(label: "habits", value: stats.habitsTotal == 0 ? "-" : "\(stats.habitsDone) of \(stats.habitsTotal)"),
            ],
            wins: wins,
            rollingOver: Array(openTitles.prefix(6))
        )
    }

    public static func weekly(_ week: [DayStats], mostRolled: [TaskRecord]) -> Recap {
        let done = week.reduce(0) { $0 + $1.tasksCompleted }
        let focus = week.reduce(0) { $0 + $1.focusMinutes }
        let habitDays = week.filter { $0.habitsTotal > 0 }
        let habitRate = habitDays.isEmpty ? nil : habitDays.reduce(0) { $0 + $1.habitRate } / Double(habitDays.count)
        var wins: [String] = []
        if let best = week.max(by: { $0.tasksCompleted < $1.tasksCompleted }), best.tasksCompleted > 0 {
            wins.append("best day: \(best.day) with \(best.tasksCompleted) tasks")
        }
        if let deep = week.max(by: { $0.focusMinutes < $1.focusMinutes }), deep.focusMinutes > 0 {
            wins.append("most focus: \(deep.day), \(deep.focusMinutes) min")
        }
        return Recap(
            kind: .weekly,
            title: "this week",
            stats: [
                .init(label: "tasks done", value: "\(done)"),
                .init(label: "focus", value: focus >= 60 ? "\(focus / 60)h \(focus % 60)m" : "\(focus) min"),
                .init(label: "habits", value: habitRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "-"),
            ],
            wins: wins,
            rollingOver: mostRolled.map { "\($0.title) (\($0.rolloverCount)×)" }
        )
    }
}

// MARK: - CSV

public enum CSV {
    /// Quotes a field if it contains a comma, quote or newline.
    public static func field(_ s: String) -> String {
        if s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }

    public static func row(_ fields: [String]) -> String {
        fields.map(field).joined(separator: ",")
    }
}
