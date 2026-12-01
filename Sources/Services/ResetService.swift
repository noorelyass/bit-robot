import AppKit
import SwiftData

/// "Reset app": erase all data, settings and stored keys, then relaunch.
/// Notion pages and the calendar are never touched.
@MainActor
enum ResetService {
    static func resetEverything(context: ModelContext) {
        do {
            try context.delete(model: TodoTask.self)
            try context.delete(model: FocusSession.self)
            try context.delete(model: Habit.self)
            try context.delete(model: HabitCheckIn.self)
            try context.save()
        } catch {
            Log.app.error("reset failed to clear data: \(error.localizedDescription, privacy: .public)")
        }
        KeychainService.delete(.notionToken)
        KeychainService.delete(.anthropicKey)
        LaunchAtLogin.set(false)
        try? FileManager.default.removeItem(at: AIService.personalityURL)
        if let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
        UserDefaults.standard.synchronize()
        Log.app.info("app reset")
        relaunch()
    }

    static func relaunch() {
        let path = Bundle.main.bundleURL.path
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"\(path)\""]
        try? task.run()
        NSApp.terminate(nil)
    }
}
