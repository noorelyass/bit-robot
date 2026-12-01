import Foundation
import SwiftData
import Observation
import RobotKit

/// Builds stats and recaps from the stores. History is kept forever.
@MainActor
@Observable
final class StatsService {
    /// AI-written recaps in the robot's voice, keyed by recap day (Phase 8 fills these).
    var aiRecaps: [String: String] = [:]
    var aiRecapLoading: Set<String> = []

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let tasks: TaskStore
    @ObservationIgnored private let habits: HabitStore
    @ObservationIgnored private let settings: AppSettings

    init(context: ModelContext, tasks: TaskStore, habits: HabitStore, settings: AppSettings) {
        self.context = context
        self.tasks = tasks
        self.habits = habits
        self.settings = settings
    }

    var clock: DayClock { settings.dayClock }
    var todayKey: String { clock.dayKey(for: Date()) }

    func input() -> StatsInput {
        let allTasks = tasks.allTasks(includeDeleted: true).map {
            TaskRecord(title: $0.title, completedAt: $0.completedAt, day: $0.day,
                       rolloverCount: $0.rolloverCount, isDeleted: $0.deletedAt != nil)
        }
        let sessions = ((try? context.fetch(FetchDescriptor<FocusSession>())) ?? []).map {
            SessionRecord(day: $0.day, isFocus: $0.kind == .focus, seconds: $0.actualSeconds)
        }
        let habitRecords = ((try? context.fetch(FetchDescriptor<Habit>(predicate: #Predicate { !$0.archived }))) ?? []).map {
            HabitRecord(id: $0.id, name: $0.name, createdDay: clock.dayKey(for: $0.createdAt), timesPerWeek: $0.timesPerWeek)
        }
        let checkIns = habits.allCheckIns().map { CheckInRecord(habitID: $0.habitID, day: $0.day) }
        return StatsInput(tasks: allTasks, sessions: sessions, habits: habitRecords, checkIns: checkIns, clock: clock)
    }

    func today() -> DayStats { StatsCalculator.day(todayKey, input()) }
    func week() -> [DayStats] { StatsCalculator.week(endingOn: todayKey, input()) }

    func mostRolledOver() -> [TaskRecord] {
        StatsCalculator.mostRolledOver(input().tasks)
    }

    func dailyRecap() -> Recap {
        let stats = today()
        let streaks = habits.habits.map { (name: $0.name, days: habits.streak($0).current) }
        return RecapBuilder.daily(stats,
                                  completedTitles: tasks.doneToday.map(\.title),
                                  openTitles: tasks.todayOpen.map(\.title),
                                  streaks: streaks)
    }

    func weeklyRecap() -> Recap {
        RecapBuilder.weekly(week(), mostRolled: mostRolledOver())
    }

    func recapKey(_ kind: Recap.Kind) -> String {
        (kind == .daily ? "d-" : "w-") + todayKey
    }

    static func shortDay(_ key: String, calendar: Calendar) -> String {
        guard let d = DayKey.date(key, calendar: calendar) else { return key }
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f.string(from: d).lowercased()
    }
}
