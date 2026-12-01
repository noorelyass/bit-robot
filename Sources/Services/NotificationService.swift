import Foundation
import UserNotifications
import Observation

/// The "important things only" channel. Per-type toggles live in Settings.
enum NotificationKind: String, CaseIterable, Identifiable {
    case focus, event, due, habit, recap
    var id: String { rawValue }

    var label: String {
        switch self {
        case .focus: return "Focus session ends"
        case .event: return "Calendar events coming up"
        case .due: return "High-priority tasks due soon"
        case .habit: return "Habit reminders"
        case .recap: return "Daily and weekly recaps"
        }
    }
}

/// Wraps UNUserNotificationCenter: permission, posting, scheduling, and quiet hours.
/// macOS Focus / Do Not Disturb is respected by the system automatically.
@MainActor
@Observable
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private let settings: AppSettings
    /// Extra quiet checks (quiet hours, calendar quiet mode) supplied by the brain.
    @ObservationIgnored var isQuiet: () -> Bool = { false }
    /// Called when a notification is clicked: (kind, payload).
    @ObservationIgnored var onOpen: ((NotificationKind, String?) -> Void)?

    private(set) var authorized = false

    init(settings: AppSettings) {
        self.settings = settings
        super.init()
        center.delegate = self
        Task { await refreshStatus() }
    }

    func refreshStatus() async {
        let s = await center.notificationSettings()
        authorized = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            authorized = try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            Log.app.error("notification permission failed: \(error.localizedDescription, privacy: .public)")
            authorized = false
        }
        return authorized
    }

    /// Shows a notification now (unless that type is off or it's quiet).
    func post(_ kind: NotificationKind, id: String, title: String, body: String, payload: String? = nil) {
        guard settings.notificationsEnabled(kind), !isQuiet() else { return }
        add(kind, id: id, title: title, body: body, payload: payload, trigger: nil)
    }

    /// Schedules a one-off notification. Skipped if it would land in quiet hours.
    func schedule(_ kind: NotificationKind, id: String, title: String, body: String, at date: Date, payload: String? = nil) {
        guard settings.notificationsEnabled(kind), date > Date(), !settings.quietHours.contains(date) else { return }
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        add(kind, id: id, title: title, body: body, payload: payload,
            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
    }

    /// Schedules a notification every day at a time. Skipped if that time is in quiet hours.
    func scheduleDaily(_ kind: NotificationKind, id: String, title: String, body: String, minutes: Int, payload: String? = nil) {
        cancel(ids: [id])
        guard settings.notificationsEnabled(kind), !settings.quietHours.contains(minuteOfDay: minutes) else { return }
        var comps = DateComponents()
        comps.hour = minutes / 60
        comps.minute = minutes % 60
        add(kind, id: id, title: title, body: body, payload: payload,
            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true))
    }

    func cancel(ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    func cancelAll(prefix: String) {
        center.getPendingNotificationRequests { requests in
            let ids = requests.map(\.identifier).filter { $0.hasPrefix(prefix) }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    private func add(_ kind: NotificationKind, id: String, title: String, body: String,
                     payload: String?, trigger: UNNotificationTrigger?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["kind": kind.rawValue, "payload": payload ?? ""]
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        center.add(request) { error in
            if let error {
                Log.app.error("notification failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // Show banners even though we're "running" (an agent app is always running).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let kindRaw = info["kind"] as? String ?? ""
        let payload = info["payload"] as? String
        Task { @MainActor in
            if let kind = NotificationKind(rawValue: kindRaw) {
                self.onOpen?(kind, payload?.isEmpty == true ? nil : payload)
            }
        }
        completionHandler()
    }
}
