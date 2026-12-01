import AppKit
import SwiftData
import UniformTypeIdentifiers
import RobotKit

/// JSON export of everything, and CSV export of tasks. Never includes secrets.
@MainActor
enum ExportService {
    private struct Export: Encodable {
        let exportedAt: Date
        let tasks: [TaskDTO]
        let focusSessions: [SessionDTO]
        let habits: [HabitDTO]
        let habitCheckIns: [CheckInDTO]
    }

    private struct TaskDTO: Encodable {
        let id: UUID, title: String, notes: String, priority: String
        let due: Date?, hasDueTime: Bool, day: String?, tags: [String]
        let createdAt: Date, updatedAt: Date, completedAt: Date?, deletedAt: Date?
        let source: String, notionPageID: String?, rolloverCount: Int, snoozeCount: Int
    }

    private struct SessionDTO: Encodable {
        let id: UUID, kind: String, start: Date, end: Date, plannedMinutes: Int
        let actualSeconds: Double, completed: Bool, taskID: UUID?, taskTitle: String?, day: String
    }

    private struct HabitDTO: Encodable {
        let id: UUID, name: String, icon: String, timesPerWeek: Int
        let reminderEnabled: Bool, reminderMinutes: Int, createdAt: Date, archived: Bool
    }

    private struct CheckInDTO: Encodable {
        let habitID: UUID, day: String, createdAt: Date
    }

    static func jsonData(context: ModelContext) throws -> Data {
        let tasks = (try? context.fetch(FetchDescriptor<TodoTask>())) ?? []
        let sessions = (try? context.fetch(FetchDescriptor<FocusSession>())) ?? []
        let habits = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
        let checkIns = (try? context.fetch(FetchDescriptor<HabitCheckIn>())) ?? []
        let export = Export(
            exportedAt: Date(),
            tasks: tasks.map {
                TaskDTO(id: $0.id, title: $0.title, notes: $0.notes, priority: $0.priority.label.lowercased(),
                        due: $0.due, hasDueTime: $0.hasDueTime, day: $0.day, tags: $0.tags,
                        createdAt: $0.createdAt, updatedAt: $0.updatedAt, completedAt: $0.completedAt,
                        deletedAt: $0.deletedAt, source: $0.sourceRaw, notionPageID: $0.notionPageID,
                        rolloverCount: $0.rolloverCount, snoozeCount: $0.snoozeCount)
            },
            focusSessions: sessions.map {
                SessionDTO(id: $0.id, kind: $0.kindRaw, start: $0.start, end: $0.end, plannedMinutes: $0.plannedMinutes,
                           actualSeconds: $0.actualSeconds, completed: $0.completed, taskID: $0.taskID,
                           taskTitle: $0.taskTitle, day: $0.day)
            },
            habits: habits.map {
                HabitDTO(id: $0.id, name: $0.name, icon: $0.icon, timesPerWeek: $0.timesPerWeek,
                         reminderEnabled: $0.reminderEnabled, reminderMinutes: $0.reminderMinutes,
                         createdAt: $0.createdAt, archived: $0.archived)
            },
            habitCheckIns: checkIns.map { CheckInDTO(habitID: $0.habitID, day: $0.day, createdAt: $0.createdAt) }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(export)
    }

    static func tasksCSV(context: ModelContext) -> Data {
        let tasks = ((try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.deletedAt == nil }))) ?? [])
            .sorted { $0.createdAt < $1.createdAt }
        let iso = ISO8601DateFormatter()
        var lines = [CSV.row(["title", "notes", "priority", "due", "has_time", "day", "tags", "created", "completed",
                              "rolled_over", "snoozed", "source"])]
        for t in tasks {
            lines.append(CSV.row([
                t.title, t.notes, t.priority.label.lowercased(),
                t.due.map(iso.string(from:)) ?? "", t.hasDueTime ? "yes" : "no", t.day ?? "",
                t.tags.joined(separator: " "), iso.string(from: t.createdAt),
                t.completedAt.map(iso.string(from:)) ?? "", "\(t.rolloverCount)", "\(t.snoozeCount)", t.sourceRaw,
            ]))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    /// Shows a save panel and writes the data.
    static func save(_ data: Data, suggestedName: String, type: UTType) {
        NSApp.activate()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [type]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            Log.app.error("export failed: \(error.localizedDescription, privacy: .public)")
            NSAlert(error: error).runModal()
        }
    }

    static func dateStamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}
