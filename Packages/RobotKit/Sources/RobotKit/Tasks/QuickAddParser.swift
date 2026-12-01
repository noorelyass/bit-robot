import Foundation

/// Deterministic natural-language parsing for quick add, e.g.
/// `finish PA3 report tmr 5pm !1 #school`.
///
/// Understands:
/// - priority: `!1` high, `!2` medium, `!3` low (also `!high`, `!med`, `!low`)
/// - tags: `#school`
/// - dates: today, tonight, tmr/tmrw/tomorrow, weekday names, "next fri",
///   "this fri", "next week", "in 3 days", "in 2 weeks", "in 2 hours",
///   "dec 5", "5 dec", "december 5th", "12/5", "12/5/2027", "2026-12-05"
/// - times: 5pm, 5:30pm, 5 pm, 17:00, noon, midnight, "at 5" (guesses pm for 1-7)
/// - connectors: on / at / by / due before a date or time are swallowed
///
/// Everything else becomes the title.
public struct QuickAddParser: Sendable {
    public var clock: DayClock
    var calendar: Calendar { clock.calendar }

    public init(clock: DayClock) {
        self.clock = clock
    }

    public struct Result: Equatable, Sendable {
        public var title: String
        public var priority: TaskPriority
        public var tags: [String]
        public var due: Date?
        public var hasTime: Bool
        /// The logical day the task belongs to (nil = no date given).
        public var dayKey: String?

        /// Whether anything besides a title was recognized.
        public var hasMetadata: Bool { priority != .none || !tags.isEmpty || due != nil }
    }

    // MARK: Vocabulary

    static let weekdays: [String: Int] = [
        "sunday": 1, "sun": 1, "monday": 2, "mon": 2, "tuesday": 3, "tue": 3, "tues": 3,
        "wednesday": 4, "wed": 4, "thursday": 5, "thu": 5, "thur": 5, "thurs": 5,
        "friday": 6, "fri": 6, "saturday": 7, "sat": 7,
    ]
    /// Abbreviations that are also ordinary words; only treated as days after on/this/next.
    static let ambiguousWeekdays: Set<String> = ["sun", "sat", "wed"]

    static let months: [String: Int] = [
        "january": 1, "jan": 1, "february": 2, "feb": 2, "march": 3, "mar": 3,
        "april": 4, "apr": 4, "may": 5, "june": 6, "jun": 6, "july": 7, "jul": 7,
        "august": 8, "aug": 8, "september": 9, "sep": 9, "sept": 9,
        "october": 10, "oct": 10, "november": 11, "nov": 11, "december": 12, "dec": 12,
    ]

    static let connectors: Set<String> = ["on", "at", "by", "due", "@"]

    typealias Time = (hour: Int, minute: Int)

    // MARK: Parse

    public func parse(_ input: String, now: Date) -> Result {
        let raw = input.split(whereSeparator: \.isWhitespace).map(String.init)
        let words = raw.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",;")) }
        var used = Set<Int>()
        var priority = TaskPriority.none
        var tags: [String] = []
        var date: DateComponents?
        var time: Time?

        var i = 0
        while i < words.count {
            let w = words[i]
            if let p = Self.priority(w) {
                priority = p
                used.insert(i)
                i += 1
                continue
            }
            if w.hasPrefix("#"), w.count > 1 {
                let tag = String(raw[i].dropFirst()).trimmingCharacters(in: CharacterSet(charactersIn: ",;."))
                if !tag.isEmpty && !tags.contains(tag) { tags.append(tag) }
                used.insert(i)
                i += 1
                continue
            }

            let isConnector = Self.connectors.contains(w)
            let j = isConnector ? i + 1 : i
            if j < words.count {
                if date == nil, let d = matchDate(words, j, prefixed: isConnector, now: now) {
                    date = d.date
                    if time == nil, let t = d.time { time = t }
                    for k in i..<(j + d.count) { used.insert(k) }
                    i = j + d.count
                    continue
                }
                if time == nil, let t = matchTime(words, j, afterAt: w == "at" || w == "@") {
                    time = t.time
                    for k in i..<(j + t.count) { used.insert(k) }
                    i = j + t.count
                    continue
                }
            }
            i += 1
        }

        // Resolve to a concrete due date.
        var due: Date?
        if var d = date {
            d.hour = time?.hour ?? 0
            d.minute = time?.minute ?? 0
            due = calendar.date(from: d)
        } else if let time {
            // Time only: the next occurrence of that time.
            var c = calendar.dateComponents([.year, .month, .day], from: now)
            c.hour = time.hour
            c.minute = time.minute
            if var candidate = calendar.date(from: c) {
                if candidate <= now {
                    candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
                }
                due = candidate
            }
        }
        let hasTime = due != nil && time != nil
        let dayKey = due.map { TaskTiming.dayKey(due: $0, hasTime: hasTime, clock: clock) }

        let titleWords = raw.indices.filter { !used.contains($0) }.map { raw[$0] }
        var title = titleWords.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if title.isEmpty { title = input.trimmingCharacters(in: .whitespaces) }

        return Result(title: title, priority: priority, tags: tags, due: due, hasTime: hasTime, dayKey: dayKey)
    }

    // MARK: Matchers

    static func priority(_ w: String) -> TaskPriority? {
        switch w {
        case "!1", "!high", "!!!", "p1": return .high
        case "!2", "!med", "!medium", "!!", "p2": return .medium
        case "!3", "!low", "p3": return .low
        default: return nil
        }
    }

    /// Logical today as a calendar date.
    private func today(_ now: Date) -> DateComponents {
        calendar.dateComponents([.year, .month, .day], from: clock.dayStart(for: now))
    }

    private func todayDate(_ now: Date) -> Date {
        calendar.date(from: today(now)) ?? now
    }

    private func components(_ date: Date) -> DateComponents {
        calendar.dateComponents([.year, .month, .day], from: date)
    }

    private func offset(_ days: Int, _ now: Date) -> DateComponents {
        components(calendar.date(byAdding: .day, value: days, to: todayDate(now)) ?? now)
    }

    /// Days from today until `weekday` (0 if today).
    private func daysUntil(_ weekday: Int, _ now: Date) -> Int {
        let current = calendar.component(.weekday, from: todayDate(now))
        return (weekday - current + 7) % 7
    }

    /// Days left in this Monday-to-Sunday week after today.
    private func daysLeftInWeek(_ now: Date) -> Int {
        let current = calendar.component(.weekday, from: todayDate(now)) // 1 = Sunday
        let mondayIndex = (current + 5) % 7                               // Mon 0 ... Sun 6
        return 6 - mondayIndex
    }

    private func matchDate(_ words: [String], _ i: Int, prefixed: Bool, now: Date)
        -> (date: DateComponents, count: Int, time: Time?)? {
        let w = words[i]
        let next = i + 1 < words.count ? words[i + 1] : nil

        switch w {
        case "today", "tod": return (today(now), 1, nil)
        case "tonight": return (today(now), 1, (20, 0))
        case "tmr", "tmrw", "tomorrow", "tomorow", "tmrrw": return (offset(1, now), 1, nil)
        default: break
        }

        if w == "next", let next {
            if next == "week" {
                return (offset(daysLeftInWeek(now) + 1, now), 2, nil) // next Monday
            }
            if let wd = Self.weekdays[next] {
                var d = daysUntil(wd, now)
                if d == 0 { d = 7 }
                // "next fri" means the Friday of next week if this week's Friday hasn't passed.
                if d <= daysLeftInWeek(now) { d += 7 }
                return (offset(d, now), 2, nil)
            }
        }
        if w == "this", let next, let wd = Self.weekdays[next] {
            return (offset(daysUntil(wd, now), now), 2, nil)
        }
        if let wd = Self.weekdays[w], prefixed || !Self.ambiguousWeekdays.contains(w) {
            return (offset(daysUntil(wd, now), now), 1, nil)
        }

        // in N days / weeks / hours / minutes
        if w == "in", let next, let n = Int(next), i + 2 < words.count {
            let unit = words[i + 2]
            switch unit {
            case "day", "days", "d": return (offset(n, now), 3, nil)
            case "week", "weeks", "wk", "wks", "w": return (offset(7 * n, now), 3, nil)
            case "hour", "hours", "hr", "hrs", "h", "min", "mins", "minute", "minutes", "m":
                let seconds = unit.hasPrefix("h") ? n * 3600 : n * 60
                let target = now.addingTimeInterval(TimeInterval(seconds))
                let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: target)
                return (DateComponents(year: c.year, month: c.month, day: c.day), 3, (c.hour ?? 0, c.minute ?? 0))
            default: break
            }
        }

        // dec 5 / december 5th (optionally followed by a year)
        if let month = Self.months[w], let next, let day = Self.dayNumber(next) {
            if i + 2 < words.count, let year = Int(words[i + 2]), (2000...2100).contains(year) {
                return valid(year: year, month: month, day: day).map { ($0, 3, nil) }
            }
            return upcoming(month: month, day: day, now: now).map { ($0, 2, nil) }
        }
        // 5 dec / 5th december
        if let day = Self.dayNumber(w), let next, let month = Self.months[next] {
            return upcoming(month: month, day: day, now: now).map { ($0, 2, nil) }
        }
        // 2026-12-05
        let iso = w.split(separator: "-").compactMap { Int($0) }
        if iso.count == 3, w.count >= 8, iso[0] >= 2000 {
            return valid(year: iso[0], month: iso[1], day: iso[2]).map { ($0, 1, nil) }
        }
        // 12/5 or 12/5/2027 (month first)
        let slash = w.split(separator: "/").compactMap { Int($0) }
        if (slash.count == 2 || slash.count == 3), w.split(separator: "/").count == slash.count {
            if slash.count == 3 {
                let year = slash[2] < 100 ? 2000 + slash[2] : slash[2]
                return valid(year: year, month: slash[0], day: slash[1]).map { ($0, 1, nil) }
            }
            return upcoming(month: slash[0], day: slash[1], now: now).map { ($0, 1, nil) }
        }
        return nil
    }

    private func valid(year: Int, month: Int, day: Int) -> DateComponents? {
        let c = DateComponents(year: year, month: month, day: day)
        guard (1...12).contains(month), (1...31).contains(day),
              let d = calendar.date(from: c), components(d) == c else { return nil }
        return c
    }

    /// This year's date, or next year's if it already passed.
    private func upcoming(month: Int, day: Int, now: Date) -> DateComponents? {
        let t = today(now)
        guard let year = t.year, let thisYear = valid(year: year, month: month, day: day) else { return nil }
        if let d = calendar.date(from: thisYear), d < todayDate(now) {
            return valid(year: year + 1, month: month, day: day)
        }
        return thisYear
    }

    static func dayNumber(_ s: String) -> Int? {
        var t = s
        for suffix in ["st", "nd", "rd", "th"] where t.hasSuffix(suffix) {
            t.removeLast(2)
            break
        }
        guard let n = Int(t), (1...31).contains(n) else { return nil }
        return n
    }

    private func matchTime(_ words: [String], _ i: Int, afterAt: Bool) -> (time: Time, count: Int)? {
        let w = words[i]
        if w == "noon" { return ((12, 0), 1) }
        if w == "midnight" { return ((23, 59), 1) }

        // Split "5:30pm" into digits and suffix.
        var body = w
        var suffix: String?
        for s in ["am", "pm", "a", "p"] where body.hasSuffix(s) && body.count > s.count {
            suffix = s
            body.removeLast(s.count)
            break
        }
        var count = 1
        if suffix == nil, i + 1 < words.count, ["am", "pm"].contains(words[i + 1]) {
            suffix = words[i + 1]
            count = 2
        }

        let parts = body.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let hour = Int(parts[0]), parts[0].count <= 2 else { return nil }
        var minute = 0
        if parts.count == 2 {
            guard parts[1].count == 2, let m = Int(parts[1]), (0..<60).contains(m) else { return nil }
            minute = m
        }

        if let suffix {
            guard (1...12).contains(hour) else { return nil }
            let pm = suffix.hasPrefix("p")
            let h = hour == 12 ? (pm ? 12 : 0) : (pm ? hour + 12 : hour)
            return ((h, minute), count)
        }
        if parts.count == 2 {
            guard (0..<24).contains(hour) else { return nil }
            return ((hour, minute), 1)
        }
        if afterAt, (1...12).contains(hour) {
            // "at 5" is almost always 5 pm; "at 9" is 9 am.
            let h = hour == 12 ? 12 : (hour <= 7 ? hour + 12 : hour)
            return ((h, 0), 1)
        }
        return nil
    }
}
