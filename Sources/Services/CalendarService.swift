import AppKit
import SwiftUI
import EventKit
import Observation

/// Read-only calendar access (covers Google calendars added to macOS Calendar).
/// Never writes to your calendar.
@MainActor
@Observable
final class CalendarService {
    enum Access: Equatable { case notDetermined, granted, denied }

    struct CalendarInfo: Identifiable, Hashable {
        let id: String
        let title: String
        let source: String
        let color: Color
    }

    struct EventInfo: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let isBusy: Bool
        let calendarID: String
    }

    private(set) var access: Access = .notDetermined
    private(set) var calendars: [CalendarInfo] = []
    /// Events from now-ish through tomorrow, in included calendars, not declined.
    private(set) var events: [EventInfo] = []
    /// Bumped on every refresh.
    private(set) var revision = 0

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var lastRefresh = Date.distantPast
    @ObservationIgnored private var changeObserver: NSObjectProtocol?

    init(settings: AppSettings) {
        self.settings = settings
        access = Self.currentAccess()
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    func requestAccess() async {
        do {
            let granted = try await store.requestFullAccessToEvents()
            access = granted ? .granted : .denied
        } catch {
            Log.ui.error("calendar access failed: \(error.localizedDescription, privacy: .public)")
            access = .denied
        }
        refresh()
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    func refreshIfStale() {
        if Date().timeIntervalSince(lastRefresh) > 5 * 60 { refresh() }
    }

    func refresh() {
        lastRefresh = Date()
        access = Self.currentAccess()
        guard access == .granted else {
            calendars = []
            events = []
            revision += 1
            return
        }
        let all = store.calendars(for: .event)
        calendars = all.map {
            CalendarInfo(id: $0.calendarIdentifier, title: $0.title, source: $0.source.title,
                         color: Color(nsColor: $0.color ?? .systemBlue))
        }.sorted { ($0.source, $0.title) < ($1.source, $1.title) }

        let excluded = settings.excludedCalendarIDs
        let included = all.filter { !excluded.contains($0.calendarIdentifier) }
        guard !included.isEmpty else {
            events = []
            revision += 1
            return
        }
        let cal = Calendar.current
        let start = Date().addingTimeInterval(-12 * 3600)
        let end = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: Date())) ?? Date().addingTimeInterval(48 * 3600)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: included)
        events = store.events(matching: predicate)
            .filter { !Self.isDeclined($0) }
            .map {
                EventInfo(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "event",
                          start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay,
                          isBusy: $0.availability != .free, calendarID: $0.calendar.calendarIdentifier)
            }
            .sorted { $0.start < $1.start }
        revision += 1
    }

    private static func isDeclined(_ event: EKEvent) -> Bool {
        event.attendees?.first(where: { $0.isCurrentUser })?.participantStatus == .declined
    }

    // MARK: Queries

    /// A timed, busy event happening right now.
    func currentEvent(at now: Date = Date()) -> EventInfo? {
        events.first { !$0.isAllDay && $0.isBusy && $0.start <= now && now < $0.end }
    }

    func nextEvent(after now: Date = Date()) -> EventInfo? {
        events.first { !$0.isAllDay && $0.start > now }
    }

    func upcomingToday(after now: Date = Date()) -> [EventInfo] {
        let cal = Calendar.current
        return events.filter { !$0.isAllDay && $0.start > now && cal.isDate($0.start, inSameDayAs: now) }
    }

    /// "now: standup (until 10:30 am)" / "next: design review at 2 pm · in 45 min"
    func nextUpText(now: Date = Date()) -> String? {
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        if let current = currentEvent(at: now) {
            return "now: \(current.title) (until \(current.end.formatted(time).lowercased()))"
        }
        guard let next = nextEvent(after: now) else { return nil }
        let minutes = Int(next.start.timeIntervalSince(now) / 60)
        let when = Calendar.current.isDate(next.start, inSameDayAs: now)
            ? next.start.formatted(time).lowercased()
            : "tmr " + next.start.formatted(time).lowercased()
        let relative = minutes < 60 ? " · in \(max(1, minutes)) min" : ""
        return "next: \(next.title) at \(when)\(relative)"
    }
}

/// Best-effort "is the screen being shared?" check. There's no public API, so this
/// looks for helper processes that only exist while sharing (Zoom's CptHost).
/// The menu bar's "Presenting" toggle covers everything else.
enum ScreenShareDetector {
    static let sharingProcesses: Set<String> = ["CptHost"]

    static func isSharing() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        return list.contains { sharingProcesses.contains($0[kCGWindowOwnerName as String] as? String ?? "") }
    }
}
