import Foundation
import SwiftData
import Observation
import RobotKit

@MainActor
@Observable
final class HabitStore {
    enum Event {
        case checkedIn(Habit, streak: StreakResult, milestone: Int?)
        case unchecked(Habit)
        case changed
    }

    private(set) var habits: [Habit] = []
    /// habit id → day keys checked in.
    private(set) var checkIns: [UUID: Set<String>] = [:]
    private(set) var todayKey = ""

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var listeners: [(Event) -> Void] = []

    init(context: ModelContext, settings: AppSettings) {
        self.context = context
        self.settings = settings
        reload()
    }

    func onEvent(_ listener: @escaping (Event) -> Void) { listeners.append(listener) }
    private func emit(_ e: Event) { listeners.forEach { $0(e) } }

    var calendar: Calendar { settings.dayClock.calendar }

    func reload() {
        todayKey = settings.dayClock.dayKey(for: Date())
        let hd = FetchDescriptor<Habit>(predicate: #Predicate { !$0.archived },
                                        sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)])
        habits = (try? context.fetch(hd)) ?? []
        let all = (try? context.fetch(FetchDescriptor<HabitCheckIn>())) ?? []
        var map: [UUID: Set<String>] = [:]
        for c in all { map[c.habitID, default: []].insert(c.day) }
        checkIns = map
    }

    func reloadIfDayChanged() {
        if settings.dayClock.dayKey(for: Date()) != todayKey { reload() }
    }

    // MARK: Queries

    func isDone(_ habit: Habit, on day: String? = nil) -> Bool {
        checkIns[habit.id]?.contains(day ?? todayKey) ?? false
    }

    func streak(_ habit: Habit) -> StreakResult {
        Streaks.compute(habit.frequency, checkIns: checkIns[habit.id] ?? [], today: todayKey, calendar: calendar)
    }

    func countThisWeek(_ habit: Habit) -> Int {
        let week = Streaks.weekStart(of: todayKey, calendar: calendar)
        return (checkIns[habit.id] ?? []).filter { $0 >= week && $0 <= todayKey }.count
    }

    /// Still needs a check-in today (daily) or this week (weekly).
    func isPending(_ habit: Habit) -> Bool {
        if isDone(habit) { return false }
        if habit.timesPerWeek > 0 { return countThisWeek(habit) < habit.timesPerWeek }
        return true
    }

    var doneTodayCount: Int { habits.filter { isDone($0) }.count }

    // MARK: Changes

    func toggleCheckIn(_ habit: Habit, day: String? = nil) {
        let key = day ?? todayKey
        if isDone(habit, on: key) {
            let id = habit.id
            let d = FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.habitID == id && $0.day == key })
            for c in (try? context.fetch(d)) ?? [] { context.delete(c) }
            context.saveOrLog()
            reload()
            emit(.unchecked(habit))
        } else {
            let before = streak(habit).current
            context.insert(HabitCheckIn(habitID: habit.id, day: key))
            context.saveOrLog()
            reload()
            let after = streak(habit)
            emit(.checkedIn(habit, streak: after, milestone: Streaks.milestone(old: before, new: after.current)))
        }
    }

    @discardableResult
    func add(name: String, icon: String, timesPerWeek: Int, reminder: Int?) -> Habit {
        let h = Habit(name: name, icon: icon.isEmpty ? "⭐️" : icon)
        h.timesPerWeek = timesPerWeek
        h.reminderEnabled = reminder != nil
        h.reminderMinutes = reminder ?? h.reminderMinutes
        h.sortOrder = (habits.map(\.sortOrder).max() ?? 0) + 1
        context.insert(h)
        context.saveOrLog()
        reload()
        emit(.changed)
        return h
    }

    func update(_ habit: Habit, _ change: (Habit) -> Void) {
        change(habit)
        context.saveOrLog()
        reload()
        emit(.changed)
    }

    /// Archived, not deleted, so history and stats stay intact.
    func archive(_ habit: Habit) {
        habit.archived = true
        context.saveOrLog()
        reload()
        emit(.changed)
    }

    func allCheckIns() -> [HabitCheckIn] {
        (try? context.fetch(FetchDescriptor<HabitCheckIn>())) ?? []
    }
}
