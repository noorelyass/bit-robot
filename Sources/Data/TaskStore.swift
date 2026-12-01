import Foundation
import SwiftData
import Observation
import RobotKit

/// All to-do operations. Views read the derived lists; every change saves right away
/// and emits an event so the robot (and later Notion sync) can react.
@MainActor
@Observable
final class TaskStore {
    enum Event {
        case added(TodoTask)
        case completed(TodoTask, clearedToday: Bool)
        case uncompleted(TodoTask)
        case snoozed(TodoTask)
        case changed(TodoTask)
        case deleted(TodoTask)
        case rolledOver(Int)
    }

    enum SnoozeOption {
        case laterToday, tomorrow, date(Date)
    }

    struct DayGroup: Identifiable {
        let id: String
        let title: String
        let tasks: [TodoTask]
    }

    @ObservationIgnored let context: ModelContext
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var listeners: [(Event) -> Void] = []
    @ObservationIgnored private var undoTimer: Timer?
    @ObservationIgnored private var lastReloadMinute = -1

    // Derived lists for the panel.
    private(set) var todayOpen: [TodoTask] = []
    private(set) var doneToday: [TodoTask] = []
    private(set) var upcoming: [DayGroup] = []
    private(set) var later: [TodoTask] = []
    private(set) var someday: [TodoTask] = []
    private(set) var todayKey = ""
    /// The last deleted task, while its undo is still offered.
    private(set) var pendingUndo: TodoTask?

    private static let lastRolloverKey = "tasks.lastRolloverDay"

    init(context: ModelContext, settings: AppSettings) {
        self.context = context
        self.settings = settings
        reload()
    }

    var clock: DayClock { settings.dayClock }
    var parser: QuickAddParser { QuickAddParser(clock: clock) }

    func onEvent(_ listener: @escaping (Event) -> Void) {
        listeners.append(listener)
    }

    private func emit(_ event: Event) {
        listeners.forEach { $0(event) }
    }

    // MARK: - Queries

    func allTasks(includeDeleted: Bool = false) -> [TodoTask] {
        let descriptor = includeDeleted
            ? FetchDescriptor<TodoTask>()
            : FetchDescriptor<TodoTask>(predicate: #Predicate { $0.deletedAt == nil })
        return (try? context.fetch(descriptor)) ?? []
    }

    func task(id: UUID) -> TodoTask? {
        let descriptor = FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    /// Recomputes the lists. Cheap; called after every change and once a minute.
    func reload() {
        let now = Date()
        let clock = self.clock
        let today = clock.dayKey(for: now)
        todayKey = today
        lastReloadMinute = Int(now.timeIntervalSince1970 / 60)
        let horizon = DayKey.adding(7, to: today, calendar: clock.calendar)

        let all = allTasks()
        let open = all.filter { !$0.isCompleted }
        let sort: (TodoTask, TodoTask) -> Bool = {
            TaskOrdering.areInIncreasingOrder($0.orderingItem(now: now, clock: clock), $1.orderingItem(now: now, clock: clock))
        }

        todayOpen = open.filter { t in
            if t.isOverdue(now: now, clock: clock) { return true }
            guard let day = t.day else { return false }
            return day <= today
        }.sorted(by: sort)
        let inToday = Set(todayOpen.map(\.id))

        let rest = open.filter { !inToday.contains($0.id) }
        let soon = rest.filter { ($0.day ?? "") > today && ($0.day ?? "") <= horizon }
        upcoming = Dictionary(grouping: soon, by: { $0.day ?? "" })
            .sorted { $0.key < $1.key }
            .map { DayGroup(id: $0.key, title: Self.dayTitle($0.key, today: today, calendar: clock.calendar),
                            tasks: $0.value.sorted(by: sort)) }
        later = rest.filter { ($0.day ?? "") > horizon }.sorted { ($0.day ?? "") < ($1.day ?? "") }
        someday = rest.filter { $0.day == nil }.sorted(by: sort)

        doneToday = all.filter { t in
            guard let c = t.completedAt else { return false }
            return clock.dayKey(for: c) == today
        }.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    /// Reloads if the minute changed (so overdue states stay fresh). Called by the heartbeat.
    func reloadIfStale() {
        if Int(Date().timeIntervalSince1970 / 60) != lastReloadMinute { reload() }
    }

    static func dayTitle(_ key: String, today: String, calendar: Calendar) -> String {
        if key == DayKey.adding(1, to: today, calendar: calendar) { return "tomorrow" }
        guard let d = DayKey.date(key, calendar: calendar) else { return key }
        let f = DateFormatter()
        f.calendar = calendar
        f.dateFormat = "EEE MMM d"
        return f.string(from: d).lowercased()
    }

    // MARK: - Changes

    private func commit() {
        context.saveOrLog()
        reload()
    }

    @discardableResult
    func add(text: String) -> TodoTask? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return add(parsed: parser.parse(trimmed, now: Date()))
    }

    @discardableResult
    func add(parsed: QuickAddParser.Result, notes: String = "") -> TodoTask {
        let now = Date()
        let task = TodoTask(title: parsed.title)
        task.notes = notes
        task.priority = parsed.priority
        task.due = parsed.due
        task.hasDueTime = parsed.hasTime
        task.tags = parsed.tags
        task.day = parsed.dayKey ?? clock.dayKey(for: now)
        task.sortOrder = insertionOrder(for: task, now: now)
        task.needsPush = true
        context.insert(task)
        commit()
        Log.ui.info("task added")
        emit(.added(task))
        return task
    }

    private func insertionOrder(for task: TodoTask, now: Date) -> Double {
        let siblings = allTasks()
            .filter { !$0.isCompleted && $0.priority == task.priority && $0.id != task.id }
            .map { $0.orderingItem(now: now, clock: clock) }
        return TaskOrdering.insertionOrder(due: task.due, among: siblings)
    }

    func toggleComplete(_ task: TodoTask) {
        if task.isCompleted {
            task.completedAt = nil
            touch(task)
            commit()
            emit(.uncompleted(task))
        } else {
            task.completedAt = Date()
            touch(task)
            commit()
            let cleared = todayOpen.isEmpty && !doneToday.isEmpty
            emit(.completed(task, clearedToday: cleared))
        }
    }

    func delete(_ task: TodoTask) {
        task.deletedAt = Date()
        touch(task)
        commit()
        pendingUndo = task
        undoTimer?.invalidate()
        undoTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.pendingUndo = nil }
        }
        emit(.deleted(task))
    }

    func undoDelete() {
        guard let task = pendingUndo else { return }
        task.deletedAt = nil
        touch(task)
        pendingUndo = nil
        undoTimer?.invalidate()
        commit()
        emit(.changed(task))
    }

    func snooze(_ task: TodoTask, _ option: SnoozeOption) {
        let cal = clock.calendar
        let now = Date()
        switch option {
        case .laterToday:
            // Three hours from now, rounded up to the next quarter hour.
            let target = now.addingTimeInterval(3 * 3600)
            let minute = cal.component(.minute, from: target)
            let rounded = cal.date(byAdding: .minute, value: (15 - minute % 15) % 15, to: target) ?? target
            task.due = cal.date(bySetting: .second, value: 0, of: rounded) ?? rounded
            task.hasDueTime = true
            task.day = clock.dayKey(for: task.due!)
        case .tomorrow:
            moveTask(task, toDay: DayKey.adding(1, to: clock.dayKey(for: now), calendar: cal))
        case .date(let date):
            moveTask(task, toDay: DayKey.from(date, calendar: cal))
        }
        task.snoozeCount += 1
        touch(task)
        commit()
        emit(.snoozed(task))
    }

    /// Moves a task to another day, keeping its due time if it has one.
    private func moveTask(_ task: TodoTask, toDay key: String) {
        let cal = clock.calendar
        task.day = key
        guard let base = DayKey.date(key, calendar: cal) else { return }
        if let due = task.due {
            if task.hasDueTime {
                let t = cal.dateComponents([.hour, .minute], from: due)
                task.due = cal.date(bySettingHour: t.hour ?? 9, minute: t.minute ?? 0, second: 0, of: base)
            } else {
                task.due = base
            }
        }
    }

    /// Applies an edit. Re-slots the task if its priority or due date changed.
    func update(_ task: TodoTask, _ change: (TodoTask) -> Void) {
        let oldPriority = task.priority
        let oldDue = task.due
        change(task)
        if task.priority != oldPriority || task.due != oldDue {
            task.sortOrder = insertionOrder(for: task, now: Date())
        }
        if let due = task.due {
            task.day = TaskTiming.dayKey(due: due, hasTime: task.hasDueTime, clock: clock)
        }
        touch(task)
        commit()
        emit(.changed(task))
    }

    /// Drag to reorder within the Today list. Only allowed within the same priority
    /// (and overdue-ness), since the list is sorted by those first.
    func move(in list: [TodoTask], from source: IndexSet, to destination: Int) {
        guard let index = source.first, list.indices.contains(index) else { return }
        let now = Date()
        let task = list[index]
        var arranged = list
        arranged.move(fromOffsets: source, toOffset: destination)
        guard let newIndex = arranged.firstIndex(where: { $0.id == task.id }) else { return }

        let overdue = task.isOverdue(now: now, clock: clock)
        func sameGroup(_ other: TodoTask?) -> TodoTask? {
            guard let other, other.priority == task.priority,
                  other.isOverdue(now: now, clock: clock) == overdue else { return nil }
            return other
        }
        let before = sameGroup(newIndex > 0 ? arranged[newIndex - 1] : nil)
        let after = sameGroup(newIndex + 1 < arranged.count ? arranged[newIndex + 1] : nil)
        guard before != nil || after != nil else {
            reload() // dropped into another priority: snap back
            return
        }
        task.sortOrder = TaskOrdering.midpoint(before: before?.sortOrder, after: after?.sortOrder)
        touch(task, push: false)
        commit()
    }

    private func touch(_ task: TodoTask, push: Bool = true) {
        task.updatedAt = Date()
        if push { task.needsPush = true }
    }

    /// Changes that came from sync: saved and shown, but not re-queued for pushing
    /// and not announced (no celebrations for edits made in Notion).
    func applyRemoteChanges(_ body: () -> Void) {
        body()
        commit()
    }

    // MARK: - Rollover

    /// At day reset, unfinished tasks from earlier days move to today and are
    /// marked "rolled over (n)". Safe to call often; it only runs once per day.
    func rolloverIfNeeded() {
        let today = clock.dayKey(for: Date())
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: Self.lastRolloverKey) != today else { return }

        var count = 0
        for task in allTasks() where Rollover.shouldRoll(day: task.day, isCompleted: task.isCompleted, today: today) {
            task.day = today
            task.rolloverCount += 1
            count += 1
        }
        defaults.set(today, forKey: Self.lastRolloverKey)
        commit()
        if count > 0 {
            Log.ui.info("rolled over \(count) task(s)")
            emit(.rolledOver(count))
        }
    }
}
