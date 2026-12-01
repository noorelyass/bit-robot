import Foundation

public enum TaskPriority: Int, Codable, CaseIterable, Sendable, Identifiable {
    case none = 0
    case high = 1
    case medium = 2
    case low = 3

    public var id: Int { rawValue }

    /// Lower sorts first; "none" sorts after low.
    public var rank: Int { self == .none ? 4 : rawValue }

    public var label: String {
        switch self {
        case .none: return "None"
        case .high: return "High"
        case .medium: return "Medium"
        case .low: return "Low"
        }
    }
}

/// Plain "yyyy-MM-dd" keys. They sort correctly as strings.
public enum DayKey {
    public static func from(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Midnight at the start of the key's calendar date.
    public static func date(_ key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    public static func adding(_ days: Int, to key: String, calendar: Calendar) -> String {
        guard let d = date(key, calendar: calendar),
              let moved = calendar.date(byAdding: .day, value: days, to: d) else { return key }
        return from(moved, calendar: calendar)
    }
}

public enum TaskTiming {
    /// The day a due date belongs to. All-day dates use their calendar date;
    /// timed ones use the logical day (so 1 AM counts as the night before).
    public static func dayKey(due: Date, hasTime: Bool, clock: DayClock) -> String {
        hasTime ? clock.dayKey(for: due) : DayKey.from(due, calendar: clock.calendar)
    }

    public static func isOverdue(due: Date?, hasTime: Bool, now: Date, clock: DayClock) -> Bool {
        guard let due else { return false }
        if hasTime { return due < now }
        return DayKey.from(due, calendar: clock.calendar) < clock.dayKey(for: now)
    }

    /// Due within the next `window` seconds and not yet overdue. Only timed tasks.
    public static func isDueSoon(due: Date?, hasTime: Bool, now: Date, within window: TimeInterval) -> Bool {
        guard let due, hasTime else { return false }
        return due >= now && due.timeIntervalSince(now) <= window
    }
}

/// Rollover: at day reset, unfinished tasks planned for an earlier day move to today.
public enum Rollover {
    public static func shouldRoll(day: String?, isCompleted: Bool, today: String) -> Bool {
        guard !isCompleted, let day else { return false }
        return day < today
    }
}

/// Sorting for the Today list: overdue first, then priority, then manual order.
/// New tasks get a manual order that slots them by due time within their priority,
/// so by default the list reads overdue → priority → due time, and dragging can
/// still rearrange tasks within a priority.
public enum TaskOrdering {
    public struct Item: Equatable, Sendable {
        public var priority: TaskPriority
        public var isOverdue: Bool
        public var sortOrder: Double
        public var due: Date?
        public init(priority: TaskPriority, isOverdue: Bool, sortOrder: Double, due: Date?) {
            self.priority = priority
            self.isOverdue = isOverdue
            self.sortOrder = sortOrder
            self.due = due
        }
    }

    public static func areInIncreasingOrder(_ a: Item, _ b: Item) -> Bool {
        if a.isOverdue != b.isOverdue { return a.isOverdue }
        if a.priority.rank != b.priority.rank { return a.priority.rank < b.priority.rank }
        return a.sortOrder < b.sortOrder
    }

    /// Sort order for a new task so it lands before the first same-priority task
    /// that's due later (undated tasks count as "latest").
    /// - Parameter siblings: existing tasks with the same priority.
    public static func insertionOrder(due: Date?, among siblings: [Item]) -> Double {
        let sorted = siblings.sorted { $0.sortOrder < $1.sortOrder }
        guard let last = sorted.last else { return 0 }
        guard let due else { return last.sortOrder + 1 }
        guard let idx = sorted.firstIndex(where: { $0.due == nil || $0.due! > due }) else {
            return last.sortOrder + 1
        }
        let after = sorted[idx].sortOrder
        let before = idx > 0 ? sorted[idx - 1].sortOrder : nil
        return midpoint(before: before, after: after)
    }

    /// A value strictly between two neighbors (either may be missing).
    public static func midpoint(before: Double?, after: Double?) -> Double {
        switch (before, after) {
        case let (b?, a?): return (b + a) / 2
        case let (b?, nil): return b + 1
        case let (nil, a?): return a - 1
        case (nil, nil): return 0
        }
    }
}
