import Foundation

/// Everything the robot can say something about. Each one is a key in lines.json.
public enum LineTrigger: String, CaseIterable, Codable, Sendable {
    // Robot interactions
    case greeting, poked, dragged, dropped, idleChatter, welcomeBack, bedtime, lateNight
    // Tasks
    case taskAdded, taskDone, allTasksDone, snoozedThird, rolledOver, overdueHighPriority, dueSoon
    // Focus
    case focusStart, focusEnd, breakEnd
    // Habits
    case habitPrompt, habitCheckIn, habitStreak
    // Calendar, recaps, AI
    case eventSoon, recapReady, weeklyRecapReady, planReady, brainError
}

/// Lines grouped by sass tier. Level 0 uses sweet, 1 mixes sweet + sassy, 2 mixes sassy + extra.
public struct LineTiers: Codable, Equatable, Sendable {
    public var sweet: [String]
    public var sassy: [String]
    public var extra: [String]

    public func lines(forSass level: Int) -> [String] {
        switch level {
        case ..<1: return sweet
        case 1: return sweet + sassy
        default: return sassy + extra
        }
    }

    public var all: [String] { sweet + sassy + extra }
}

public struct LineLibrary: Sendable {
    public let tiers: [LineTrigger: LineTiers]

    public init(tiers: [LineTrigger: LineTiers]) {
        self.tiers = tiers
    }

    public init(json data: Data) throws {
        let raw = try JSONDecoder().decode([String: LineTiers].self, from: data)
        var out: [LineTrigger: LineTiers] = [:]
        for (key, value) in raw {
            if let trigger = LineTrigger(rawValue: key) { out[trigger] = value }
        }
        tiers = out
    }

    /// The lines.json that ships with the app.
    public static let bundled: LineLibrary = {
        guard let url = Bundle.module.url(forResource: "lines", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let library = try? LineLibrary(json: data) else {
            assertionFailure("lines.json missing or invalid")
            return LineLibrary(tiers: [:])
        }
        return library
    }()
}

/// Lines already said today, so the robot doesn't repeat itself.
public struct LineHistory: Codable, Equatable, Sendable {
    public var dayKey: String
    public var used: Set<String>

    public init(dayKey: String = "", used: Set<String> = []) {
        self.dayKey = dayKey
        self.used = used
    }
}

public struct LinePicker: Sendable {
    public let library: LineLibrary
    public private(set) var history: LineHistory

    public init(library: LineLibrary, history: LineHistory = LineHistory()) {
        self.library = library
        self.history = history
    }

    /// Picks a line for `trigger` at the given sass level, avoiding repeats within
    /// the day, and fills in {placeholders} from `context`. Lines whose placeholders
    /// can't all be filled are skipped. Returns nil if nothing fits.
    public mutating func pick(_ trigger: LineTrigger, sass: Int, dayKey: String,
                              context: [String: String] = [:]) -> String? {
        var rng = SystemRandomNumberGenerator()
        return pick(trigger, sass: sass, dayKey: dayKey, context: context, using: &rng)
    }

    public mutating func pick<R: RandomNumberGenerator>(_ trigger: LineTrigger, sass: Int, dayKey: String,
                                                        context: [String: String] = [:],
                                                        using rng: inout R) -> String? {
        guard let tiers = library.tiers[trigger] else { return nil }
        if history.dayKey != dayKey { history = LineHistory(dayKey: dayKey) }

        let fillable = { (line: String) in Self.placeholders(in: line).isSubset(of: Set(context.keys)) }
        var candidates = tiers.lines(forSass: sass).filter(fillable)
        if candidates.isEmpty { candidates = tiers.all.filter(fillable) }
        guard !candidates.isEmpty else { return nil }

        let fresh = candidates.filter { !history.used.contains(Self.historyKey(trigger, $0)) }
        let pool = fresh.isEmpty ? candidates : fresh
        let template = pool.randomElement(using: &rng)!
        history.used.insert(Self.historyKey(trigger, template))
        return Self.fill(template, with: context)
    }

    static func historyKey(_ trigger: LineTrigger, _ line: String) -> String {
        trigger.rawValue + "|" + line
    }

    /// Names inside {braces}.
    public static func placeholders(in line: String) -> Set<String> {
        var out = Set<String>()
        var current: String?
        for ch in line {
            if ch == "{" {
                current = ""
            } else if ch == "}", let name = current {
                out.insert(name)
                current = nil
            } else if current != nil {
                current!.append(ch)
            }
        }
        return out
    }

    public static func fill(_ template: String, with context: [String: String]) -> String {
        var s = template
        for (key, value) in context {
            s = s.replacingOccurrences(of: "{\(key)}", with: value)
        }
        return s
    }
}
