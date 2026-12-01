import Foundation
import SwiftData
import RobotKit

enum FocusKind: String, Codable, CaseIterable {
    case focus, shortBreak, longBreak

    var label: String {
        switch self {
        case .focus: return "focus"
        case .shortBreak: return "short break"
        case .longBreak: return "long break"
        }
    }

    var isBreak: Bool { self != .focus }
}

/// One focus or break session, logged whether it finished or was abandoned.
@Model
final class FocusSession {
    @Attribute(.unique) var id: UUID = UUID()
    var kindRaw: String = FocusKind.focus.rawValue
    var start: Date = Date()
    var end: Date = Date()
    var plannedMinutes: Int = 25
    /// Time actually spent (excludes pauses).
    var actualSeconds: Double = 0
    /// true = ran to the end, false = skipped or ended early.
    var completed: Bool = false
    var taskID: UUID?
    var taskTitle: String?
    /// Logical day key, for stats.
    var day: String = ""

    init(kind: FocusKind) {
        self.kindRaw = kind.rawValue
    }

    var kind: FocusKind { FocusKind(rawValue: kindRaw) ?? .focus }
    var actualMinutes: Int { Int((actualSeconds / 60).rounded()) }
}

@Model
final class Habit {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    /// An emoji shown in the panel (never inside the robot's bubbles).
    var icon: String = "⭐️"
    /// 0 = daily, N > 0 = N times per week.
    var timesPerWeek: Int = 0
    var reminderEnabled: Bool = false
    /// Minutes after midnight.
    var reminderMinutes: Int = 18 * 60
    var createdAt: Date = Date()
    var archived: Bool = false
    var sortOrder: Double = 0

    init(name: String, icon: String = "⭐️") {
        self.name = name
        self.icon = icon
    }

    var frequency: HabitFrequency {
        timesPerWeek > 0 ? .weekly(times: timesPerWeek) : .daily
    }

    var frequencyLabel: String {
        timesPerWeek > 0 ? "\(timesPerWeek)× a week" : "daily"
    }
}

@Model
final class HabitCheckIn {
    @Attribute(.unique) var id: UUID = UUID()
    var habitID: UUID = UUID()
    /// Logical day key.
    var day: String = ""
    var createdAt: Date = Date()

    init(habitID: UUID, day: String) {
        self.habitID = habitID
        self.day = day
    }
}
