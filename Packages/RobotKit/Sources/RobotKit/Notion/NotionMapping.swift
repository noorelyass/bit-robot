import Foundation

/// One property in a Notion database schema.
public struct NotionProperty: Equatable, Sendable, Identifiable {
    public var id: String { name }
    public var name: String
    /// Notion type: title, checkbox, status, select, multi_select, date, ...
    public var type: String
    /// Option names for select / multi_select / status.
    public var options: [String]
    /// Status groups: group name → option names (e.g. "Complete" → ["Done"]).
    public var groups: [String: [String]]

    public init(name: String, type: String, options: [String] = [], groups: [String: [String]] = [:]) {
        self.name = name
        self.type = type
        self.options = options
        self.groups = groups
    }

    /// Reads the `properties` object of a database.
    public static func schema(fromDatabase db: JSONValue) -> [NotionProperty] {
        guard let props = db["properties"]?.object else { return [] }
        return props.map { name, value in
            let type = value["type"]?.string ?? ""
            let body = value[type]
            let optionList = body?["options"]?.array ?? []
            let options = optionList.compactMap { $0["name"]?.string }
            var idToName: [String: String] = [:]
            for o in optionList {
                if let id = o["id"]?.string, let n = o["name"]?.string { idToName[id] = n }
            }
            var groups: [String: [String]] = [:]
            for g in body?["groups"]?.array ?? [] {
                guard let gName = g["name"]?.string else { continue }
                groups[gName] = (g["option_ids"]?.array ?? []).compactMap { $0.string }.compactMap { idToName[$0] }
            }
            return NotionProperty(name: name, type: type, options: options, groups: groups)
        }.sorted { $0.name < $1.name }
    }
}

/// A task as seen in Notion.
public struct RemoteTask: Equatable, Sendable {
    public var pageID: String
    public var title: String
    public var isDone: Bool
    public var priority: TaskPriority
    public var due: Date?
    public var hasTime: Bool
    public var tags: [String]
    public var lastEdited: Date
    public var archived: Bool
}

/// The local fields that get pushed.
public struct LocalTaskSnapshot: Equatable, Sendable {
    public var title: String
    public var isDone: Bool
    public var priority: TaskPriority
    public var due: Date?
    public var hasTime: Bool
    public var tags: [String]

    public init(title: String, isDone: Bool, priority: TaskPriority, due: Date?, hasTime: Bool, tags: [String]) {
        self.title = title
        self.isDone = isDone
        self.priority = priority
        self.due = due
        self.hasTime = hasTime
        self.tags = tags
    }
}

/// Which Notion properties hold which task fields.
public struct NotionMapping: Codable, Equatable, Sendable {
    public enum DoneKind: String, Codable, Sendable { case checkbox, status }

    public var title: String
    public var done: String?
    public var doneKind: DoneKind
    /// For status properties: the option meaning done / not done.
    public var doneValue: String?
    public var notDoneValue: String?
    public var priority: String?
    /// "high" / "medium" / "low" → the select option name in Notion.
    public var priorityOptions: [String: String]
    public var due: String?
    public var tags: String?

    public init(title: String, done: String? = nil, doneKind: DoneKind = .checkbox, doneValue: String? = nil,
                notDoneValue: String? = nil, priority: String? = nil, priorityOptions: [String: String] = [:],
                due: String? = nil, tags: String? = nil) {
        self.title = title
        self.done = done
        self.doneKind = doneKind
        self.doneValue = doneValue
        self.notDoneValue = notDoneValue
        self.priority = priority
        self.priorityOptions = priorityOptions
        self.due = due
        self.tags = tags
    }

    // MARK: Auto-detection

    /// Sensible guesses from property names and types. nil if there's no title property.
    public static func autoDetect(_ props: [NotionProperty]) -> NotionMapping? {
        guard let title = props.first(where: { $0.type == "title" }) else { return nil }
        var m = NotionMapping(title: title.name)

        func named(_ type: String, _ hints: [String]) -> NotionProperty? {
            let ofType = props.filter { $0.type == type }
            for hint in hints {
                if let p = ofType.first(where: { $0.name.lowercased().contains(hint) }) { return p }
            }
            return nil
        }

        if let check = named("checkbox", ["done", "complete", "finished", "checked"]) ?? props.first(where: { $0.type == "checkbox" }) {
            m.done = check.name
            m.doneKind = .checkbox
        } else if let status = props.first(where: { $0.type == "status" }) {
            m.done = status.name
            m.doneKind = .status
            m.doneValue = status.groups["Complete"]?.first
                ?? status.options.first { ["done", "complete", "completed", "finished"].contains($0.lowercased()) }
                ?? status.options.last
            m.notDoneValue = status.groups["To-do"]?.first ?? status.options.first { $0 != m.doneValue }
        }

        if let prio = named("select", ["priority", "prio", "importance"]) {
            m.priority = prio.name
            m.priorityOptions = guessPriorityOptions(prio.options)
        }
        m.due = (named("date", ["due", "deadline", "when", "date"]) ?? props.first { $0.type == "date" })?.name
        m.tags = (named("multi_select", ["tag", "label", "project", "category", "area"])
                  ?? props.first { $0.type == "multi_select" })?.name
        return m
    }

    static func guessPriorityOptions(_ options: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for option in options {
            if let p = priority(fromOption: option, mapping: [:]), p != .none, out[p.key] == nil {
                out[p.key] = option
            }
        }
        return out
    }

    /// Option name → priority, using the explicit mapping first, then common names.
    static func priority(fromOption option: String, mapping: [String: String]) -> TaskPriority? {
        for (key, value) in mapping where value == option {
            return TaskPriority(key: key)
        }
        let o = option.lowercased()
        if ["high", "urgent", "p1", "1", "critical", "!1"].contains(where: { o == $0 || o.hasPrefix($0 + " ") || o.contains("high") }) { return .high }
        if ["medium", "med", "normal", "p2", "2", "!2"].contains(where: { o == $0 || o.hasPrefix($0 + " ") || o.contains("medium") }) { return .medium }
        if ["low", "p3", "3", "someday", "!3"].contains(where: { o == $0 || o.hasPrefix($0 + " ") || o.contains("low") }) { return .low }
        return nil
    }

    // MARK: Decode (Notion page → task)

    public func decode(page: JSONValue, calendar: Calendar) -> RemoteTask? {
        guard let id = page["id"]?.string, let props = page["properties"] else { return nil }
        let title = (props[title]?["title"]?.array ?? []).compactMap { $0["plain_text"]?.string }.joined()

        var isDone = false
        if let done, let prop = props[done] {
            switch doneKind {
            case .checkbox: isDone = prop["checkbox"]?.bool ?? false
            case .status: isDone = prop["status"]?["name"]?.string == doneValue && doneValue != nil
            }
        }

        var priority = TaskPriority.none
        if let p = self.priority, let name = props[p]?["select"]?["name"]?.string {
            priority = Self.priority(fromOption: name, mapping: priorityOptions) ?? .none
        }

        var due: Date?
        var hasTime = false
        if let d = self.due, let start = props[d]?["date"]?["start"]?.string {
            (due, hasTime) = NotionDates.parse(start, calendar: calendar)
        }

        var tags: [String] = []
        if let t = self.tags {
            tags = (props[t]?["multi_select"]?.array ?? []).compactMap { $0["name"]?.string }
        }

        let edited = page["last_edited_time"]?.string.flatMap(NotionDates.timestamp) ?? .distantPast
        let archived = (page["archived"]?.bool ?? false) || (page["in_trash"]?.bool ?? false)
        return RemoteTask(pageID: id, title: title.isEmpty ? "untitled" : title, isDone: isDone, priority: priority,
                          due: due, hasTime: hasTime, tags: tags, lastEdited: edited, archived: archived)
    }

    // MARK: Encode (task → Notion properties)

    public func encode(_ task: LocalTaskSnapshot, calendar: Calendar) -> JSONValue {
        var props: [String: JSONValue] = [
            title: .object(["title": .array([.object(["text": .object(["content": .string(task.title)])])])]),
        ]
        if let done {
            switch doneKind {
            case .checkbox:
                props[done] = .object(["checkbox": .bool(task.isDone)])
            case .status:
                if let value = task.isDone ? doneValue : notDoneValue {
                    props[done] = .object(["status": .object(["name": .string(value)])])
                }
            }
        }
        if let p = priority {
            if task.priority != .none, let option = priorityOptions[task.priority.key] {
                props[p] = .object(["select": .object(["name": .string(option)])])
            } else {
                props[p] = .object(["select": .null])
            }
        }
        if let d = due {
            if let date = task.due {
                props[d] = .object(["date": .object(["start": .string(NotionDates.format(date, hasTime: task.hasTime, calendar: calendar))])])
            } else {
                props[d] = .object(["date": .null])
            }
        }
        if let t = tags {
            // Notion doesn't allow commas in option names.
            let names = task.tags.map { $0.replacingOccurrences(of: ",", with: " ") }
            props[t] = .object(["multi_select": .array(names.map { .object(["name": .string($0)]) })])
        }
        return .object(props)
    }
}

extension TaskPriority {
    /// "high" / "medium" / "low" (used as mapping keys).
    public var key: String {
        switch self {
        case .high: return "high"
        case .medium: return "medium"
        case .low: return "low"
        case .none: return "none"
        }
    }

    public init?(key: String) {
        switch key {
        case "high": self = .high
        case "medium": self = .medium
        case "low": self = .low
        case "none": self = .none
        default: return nil
        }
    }
}

public enum NotionDates {
    /// "2026-12-01" (all-day) or an ISO 8601 date-time.
    public static func parse(_ s: String, calendar: Calendar) -> (Date?, Bool) {
        if s.count == 10 {
            let parts = s.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return (nil, false) }
            return (calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])), false)
        }
        return (timestamp(s), true)
    }

    public static func timestamp(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    public static func format(_ date: Date, hasTime: Bool, calendar: Calendar) -> String {
        if !hasTime { return DayKey.from(date, calendar: calendar) }
        let f = ISO8601DateFormatter()
        f.timeZone = calendar.timeZone
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    public static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }
}

/// Last-edited wins.
///
/// Notion's `last_edited_time` is rounded down to the minute, so a tie goes to the
/// local copy (whose timestamp is exact and therefore at least as recent).
public enum ConflictResolver {
    public enum Decision: Equatable, Sendable { case keepLocal, takeRemote }

    public static func resolve(localUpdatedAt: Date, remoteEditedAt: Date) -> Decision {
        let remoteMinute = floor(remoteEditedAt.timeIntervalSince1970 / 60)
        let localMinute = floor(localUpdatedAt.timeIntervalSince1970 / 60)
        return remoteMinute > localMinute ? .takeRemote : .keepLocal
    }
}
