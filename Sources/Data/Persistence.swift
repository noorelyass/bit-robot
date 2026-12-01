import Foundation
import SwiftData

/// The SwiftData store lives in ~/Library/Application Support/com.noorelyass.robot/Robot.store.
/// Adding models or properties with defaults migrates automatically.
@MainActor
enum Persistence {
    static let schema = Schema([
        TodoTask.self,
        FocusSession.self,
        Habit.self,
        HabitCheckIn.self,
    ])

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("com.noorelyass.robot", isDirectory: true)
    }

    static func makeContainer() -> ModelContainer {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let config = ModelConfiguration(schema: schema, url: directory.appendingPathComponent("Robot.store"))
        do {
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            // Never silently start fresh on top of real data: keep the old file and
            // run in memory so nothing gets overwritten. The error is logged for debugging.
            Log.app.fault("could not open data store: \(error.localizedDescription, privacy: .public)")
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try! ModelContainer(for: schema, configurations: memory)
        }
    }
}

extension ModelContext {
    /// Saves immediately (crash-safe: every change is persisted right away).
    func saveOrLog() {
        do {
            try save()
        } catch {
            Log.app.error("save failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
