import Foundation
import Observation
import RobotKit

enum RobotSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }

    /// Points per sprite pixel. Whole numbers only, so pixels stay crisp.
    var scale: Int {
        switch self {
        case .small: return 3
        case .medium: return 4
        case .large: return 5
        }
    }

    var displayName: String { rawValue.capitalized }
}

enum WanderSpeed: String, CaseIterable, Identifiable {
    case slow, normal, fast
    var id: String { rawValue }

    /// Sprite pixels per second.
    var pixelsPerSecond: Double {
        switch self {
        case .slow: return 4
        case .normal: return 6
        case .fast: return 9
        }
    }

    var displayName: String { rawValue.capitalized }
}

/// User preferences, persisted to UserDefaults. (Secrets go to Keychain, never here.)
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()
    static let defaultRobotName = "Bit"

    @ObservationIgnored private let defaults = UserDefaults.standard

    private enum Keys {
        static let name = "robot.name"
        static let size = "robot.size"
        static let palette = "robot.palette"
        static let wandering = "robot.wandering"
        static let wanderSpeed = "robot.wanderSpeed"
        static let sass = "robot.sassLevel"
        static let dayReset = "day.resetMinutes"
        static let quietStart = "day.quietStartMinutes"
        static let quietEnd = "day.quietEndMinutes"
        static let focusMinutes = "focus.minutes"
        static let shortBreak = "focus.shortBreak"
        static let longBreak = "focus.longBreak"
        static let rounds = "focus.rounds"
        static let autoBreaks = "focus.autoStartBreaks"
        static let sounds = "focus.sounds"
        static let notify = "notify."
        static let recapMinutes = "recap.minutes"
        static let weeklyRecapDay = "recap.weeklyDay"
        static let excludedCalendars = "calendar.excluded"
        static let eventLead = "calendar.leadMinutes"
        static let dimDuringEvents = "calendar.dim"
        static let aiModel = "ai.model"
        static let aiBudget = "ai.monthlyBudget"
        static let aiParse = "ai.parseFallback"
        static let aiRecaps = "ai.recaps"
    }

    // MARK: Robot

    var robotName: String {
        didSet { defaults.set(robotName, forKey: Keys.name) }
    }

    var robotSize: RobotSize {
        didSet { defaults.set(robotSize.rawValue, forKey: Keys.size) }
    }

    var paletteID: PaletteID {
        didSet { defaults.set(paletteID.rawValue, forKey: Keys.palette) }
    }

    var wanderingEnabled: Bool {
        didSet { defaults.set(wanderingEnabled, forKey: Keys.wandering) }
    }

    var wanderSpeed: WanderSpeed {
        didSet { defaults.set(wanderSpeed.rawValue, forKey: Keys.wanderSpeed) }
    }

    /// 0 = sweet, 1 = lightly sassy, 2 = extra.
    var sassLevel: Int {
        didSet { defaults.set(sassLevel, forKey: Keys.sass) }
    }

    // MARK: Day

    /// Minutes after midnight when a new day starts (default 4:00 AM).
    var dayResetMinutes: Int {
        didSet { defaults.set(dayResetMinutes, forKey: Keys.dayReset) }
    }

    var quietStartMinutes: Int {
        didSet { defaults.set(quietStartMinutes, forKey: Keys.quietStart) }
    }

    var quietEndMinutes: Int {
        didSet { defaults.set(quietEndMinutes, forKey: Keys.quietEnd) }
    }

    // MARK: Recaps

    /// When the end-of-day recap appears (default 9:00 PM).
    var recapMinutes: Int { didSet { defaults.set(recapMinutes, forKey: Keys.recapMinutes) } }
    /// Weekday for the weekly recap (1 = Sunday ... 7 = Saturday).
    var weeklyRecapWeekday: Int { didSet { defaults.set(weeklyRecapWeekday, forKey: Keys.weeklyRecapDay) } }

    // MARK: Calendar

    /// Calendars to ignore (so newly added calendars are included by default).
    var excludedCalendarIDs: Set<String> {
        didSet { defaults.set(Array(excludedCalendarIDs), forKey: Keys.excludedCalendars) }
    }
    var eventLeadMinutes: Int { didSet { defaults.set(eventLeadMinutes, forKey: Keys.eventLead) } }
    /// Go 40% see-through during meetings.
    var dimDuringEvents: Bool { didSet { defaults.set(dimDuringEvents, forKey: Keys.dimDuringEvents) } }

    // MARK: Claude (the API key itself lives in the Keychain)

    static let defaultAIModel = "claude-sonnet-5-5"
    var aiModel: String {
        didSet { defaults.set(aiModel, forKey: Keys.aiModel) }
    }
    /// Soft monthly spend warning in USD (0 = off).
    var aiMonthlyBudget: Double { didSet { defaults.set(aiMonthlyBudget, forKey: Keys.aiBudget) } }
    var aiParseFallback: Bool { didSet { defaults.set(aiParseFallback, forKey: Keys.aiParse) } }
    var aiRecaps: Bool { didSet { defaults.set(aiRecaps, forKey: Keys.aiRecaps) } }

    // MARK: Focus

    var focusMinutes: Int { didSet { defaults.set(focusMinutes, forKey: Keys.focusMinutes) } }
    var shortBreakMinutes: Int { didSet { defaults.set(shortBreakMinutes, forKey: Keys.shortBreak) } }
    var longBreakMinutes: Int { didSet { defaults.set(longBreakMinutes, forKey: Keys.longBreak) } }
    var roundsBeforeLongBreak: Int { didSet { defaults.set(roundsBeforeLongBreak, forKey: Keys.rounds) } }
    var autoStartBreaks: Bool { didSet { defaults.set(autoStartBreaks, forKey: Keys.autoBreaks) } }
    var soundsEnabled: Bool { didSet { defaults.set(soundsEnabled, forKey: Keys.sounds) } }

    var pomodoro: PomodoroPlan {
        PomodoroPlan(focusMinutes: focusMinutes, shortBreakMinutes: shortBreakMinutes,
                     longBreakMinutes: longBreakMinutes, roundsBeforeLongBreak: roundsBeforeLongBreak)
    }

    // MARK: Notifications (per type)

    var notificationToggles: [NotificationKind: Bool] {
        didSet {
            for (kind, on) in notificationToggles { defaults.set(on, forKey: Keys.notify + kind.rawValue) }
        }
    }

    func notificationsEnabled(_ kind: NotificationKind) -> Bool { notificationToggles[kind] ?? true }

    // MARK: Derived

    /// What the robot calls itself. Falls back to the default if the field is blank.
    var displayName: String {
        let trimmed = robotName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultRobotName : trimmed
    }

    var dayClock: DayClock { DayClock(resetMinutes: dayResetMinutes) }
    var quietHours: TimeWindow { TimeWindow(startMinutes: quietStartMinutes, endMinutes: quietEndMinutes) }

    private init() {
        let defaults = UserDefaults.standard
        func int(_ key: String, _ fallback: Int) -> Int { defaults.object(forKey: key) as? Int ?? fallback }
        robotName = defaults.string(forKey: Keys.name) ?? Self.defaultRobotName
        robotSize = defaults.string(forKey: Keys.size).flatMap(RobotSize.init(rawValue:)) ?? .medium
        paletteID = defaults.string(forKey: Keys.palette).flatMap(PaletteID.init(rawValue:)) ?? .pastelBlue
        wanderingEnabled = defaults.object(forKey: Keys.wandering) as? Bool ?? true
        wanderSpeed = defaults.string(forKey: Keys.wanderSpeed).flatMap(WanderSpeed.init(rawValue:)) ?? .normal
        sassLevel = min(max(int(Keys.sass, 1), 0), 2)
        dayResetMinutes = int(Keys.dayReset, 4 * 60)
        quietStartMinutes = int(Keys.quietStart, 23 * 60 + 30)
        quietEndMinutes = int(Keys.quietEnd, 8 * 60)
        excludedCalendarIDs = Set(defaults.stringArray(forKey: Keys.excludedCalendars) ?? [])
        eventLeadMinutes = int(Keys.eventLead, 10)
        dimDuringEvents = defaults.object(forKey: Keys.dimDuringEvents) as? Bool ?? true
        let model = defaults.string(forKey: Keys.aiModel)?.trimmingCharacters(in: .whitespaces) ?? ""
        aiModel = model.isEmpty ? Self.defaultAIModel : model
        aiMonthlyBudget = defaults.object(forKey: Keys.aiBudget) as? Double ?? 10
        aiParseFallback = defaults.object(forKey: Keys.aiParse) as? Bool ?? true
        aiRecaps = defaults.object(forKey: Keys.aiRecaps) as? Bool ?? true
        recapMinutes = int(Keys.recapMinutes, 21 * 60)
        weeklyRecapWeekday = int(Keys.weeklyRecapDay, 1)
        focusMinutes = int(Keys.focusMinutes, 25)
        shortBreakMinutes = int(Keys.shortBreak, 5)
        longBreakMinutes = int(Keys.longBreak, 15)
        roundsBeforeLongBreak = int(Keys.rounds, 4)
        autoStartBreaks = defaults.object(forKey: Keys.autoBreaks) as? Bool ?? false
        soundsEnabled = defaults.object(forKey: Keys.sounds) as? Bool ?? true
        var toggles: [NotificationKind: Bool] = [:]
        for kind in NotificationKind.allCases {
            toggles[kind] = defaults.object(forKey: Keys.notify + kind.rawValue) as? Bool ?? true
        }
        notificationToggles = toggles
    }
}
