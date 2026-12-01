import Foundation
import SwiftData
import RobotKit

/// A to-do. Every property has a default so future schema changes migrate automatically.
@Model
final class TodoTask {
    @Attribute(.unique) var id: UUID = UUID()
    var title: String = ""
    var notes: String = ""
    var priorityRaw: Int = 0
    var due: Date?
    var hasDueTime: Bool = false
    /// The logical day (yyyy-MM-dd) the task is planned for. nil = no date.
    var day: String?
    var tags: [String] = []
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var completedAt: Date?
    /// Soft delete, so undo works and Notion sync can archive the page.
    var deletedAt: Date?
    var sourceRaw: String = TaskSource.local.rawValue
    var notionPageID: String?
    var rolloverCount: Int = 0
    var snoozeCount: Int = 0
    var sortOrder: Double = 0
    /// Local changes not yet pushed to Notion (offline queue).
    var needsPush: Bool = false

    init(title: String) {
        self.title = title
    }

    var priority: TaskPriority {
        get { TaskPriority(rawValue: priorityRaw) ?? .none }
        set { priorityRaw = newValue.rawValue }
    }

    var source: TaskSource {
        get { TaskSource(rawValue: sourceRaw) ?? .local }
        set { sourceRaw = newValue.rawValue }
    }

    var isCompleted: Bool { completedAt != nil }

    func isOverdue(now: Date = Date(), clock: DayClock) -> Bool {
        !isCompleted && TaskTiming.isOverdue(due: due, hasTime: hasDueTime, now: now, clock: clock)
    }

    func orderingItem(now: Date, clock: DayClock) -> TaskOrdering.Item {
        .init(priority: priority, isOverdue: isOverdue(now: now, clock: clock), sortOrder: sortOrder, due: due)
    }
}

enum TaskSource: String, Codable {
    case local, notion
}
