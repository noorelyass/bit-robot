import Foundation

/// The app's notion of "today". The day starts at a reset time (default 4:00 AM)
/// instead of midnight, so a 1 AM work session still counts as the previous day.
public struct DayClock: Sendable {
    /// Minutes after midnight when a new day begins.
    public var resetMinutes: Int
    public var calendar: Calendar

    public init(resetMinutes: Int = 4 * 60, calendar: Calendar = .current) {
        self.resetMinutes = min(max(resetMinutes, 0), 24 * 60 - 1)
        self.calendar = calendar
    }

    private func reset(on date: Date) -> Date {
        calendar.date(bySettingHour: resetMinutes / 60, minute: resetMinutes % 60, second: 0, of: date)
            ?? calendar.startOfDay(for: date)
    }

    /// When the logical day containing `date` began.
    public func dayStart(for date: Date) -> Date {
        let today = reset(on: date)
        if today <= date { return today }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: date) ?? date
        return reset(on: yesterday)
    }

    /// When the logical day containing `date` ends (the next reset).
    public func nextReset(after date: Date) -> Date {
        let start = dayStart(for: date)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return reset(on: tomorrow)
    }

    /// "yyyy-MM-dd" of the logical day, e.g. 1:30 AM on the 5th → the 4th.
    public func dayKey(for date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: dayStart(for: date))
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public func isSameDay(_ a: Date, _ b: Date) -> Bool { dayKey(for: a) == dayKey(for: b) }
}

/// A daily time range like quiet hours. May wrap past midnight (23:30 to 08:00).
public struct TimeWindow: Equatable, Sendable {
    public var startMinutes: Int
    public var endMinutes: Int

    public init(startMinutes: Int, endMinutes: Int) {
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
    }

    public func contains(minuteOfDay m: Int) -> Bool {
        if startMinutes == endMinutes { return false }
        if startMinutes < endMinutes { return m >= startMinutes && m < endMinutes }
        return m >= startMinutes || m < endMinutes
    }

    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return contains(minuteOfDay: (c.hour ?? 0) * 60 + (c.minute ?? 0))
    }
}
