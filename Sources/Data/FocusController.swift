import Foundation
import SwiftData
import Observation
import RobotKit

/// Pomodoro timer: focus → short break (→ long break every N rounds).
/// Logs every session, including skipped and abandoned ones.
/// The 1-second ticker only runs while a session is running.
@MainActor
@Observable
final class FocusController {
    enum Status: Equatable {
        case idle, running, paused
    }

    enum Event {
        case started(FocusKind)
        case finished(FocusKind, completed: Bool)
        case paused, resumed
    }

    private(set) var status: Status = .idle
    private(set) var kind: FocusKind = .focus
    /// Seconds left (updated every second while running).
    private(set) var remaining: TimeInterval = 0
    private(set) var planned: TimeInterval = 0
    /// Focus rounds completed in the current cycle (for long breaks).
    private(set) var roundsCompleted = 0
    private(set) var linkedTaskID: UUID?
    private(set) var linkedTaskTitle: String?
    /// Bumped whenever a session is logged, so views can refetch.
    private(set) var logRevision = 0

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var listeners: [(Event) -> Void] = []
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var sessionStart: Date?
    @ObservationIgnored private var runningSince: Date?
    @ObservationIgnored private var activeBeforePause: TimeInterval = 0

    init(context: ModelContext, settings: AppSettings) {
        self.context = context
        self.settings = settings
    }

    func onEvent(_ listener: @escaping (Event) -> Void) { listeners.append(listener) }
    private func emit(_ e: Event) { listeners.forEach { $0(e) } }

    var isActive: Bool { status != .idle }
    var isFocusing: Bool { isActive && kind == .focus }
    var progress: Double { planned > 0 ? min(1, max(0, 1 - remaining / planned)) : 0 }

    private var activeSeconds: TimeInterval {
        activeBeforePause + (runningSince.map { Date().timeIntervalSince($0) } ?? 0)
    }

    // MARK: Controls

    func startFocus(task: TodoTask? = nil, minutes: Int? = nil) {
        if isActive { finish(completed: false) }
        linkedTaskID = task?.id
        linkedTaskTitle = task?.title
        begin(.focus, minutes: minutes ?? settings.focusMinutes)
    }

    func startBreak() {
        if isActive { finish(completed: false) }
        let long = settings.pomodoro.isLongBreak(afterRound: roundsCompleted)
        begin(long ? .longBreak : .shortBreak,
              minutes: long ? settings.longBreakMinutes : settings.shortBreakMinutes)
    }

    func link(_ task: TodoTask?) {
        linkedTaskID = task?.id
        linkedTaskTitle = task?.title
    }

    func pause() {
        guard status == .running else { return }
        activeBeforePause = activeSeconds
        runningSince = nil
        status = .paused
        ticker?.invalidate()
        emit(.paused)
    }

    func resume() {
        guard status == .paused else { return }
        runningSince = Date()
        status = .running
        startTicker()
        emit(.resumed)
    }

    /// Ends the current session early (logged as not completed) and moves on:
    /// skipping focus starts a break; skipping a break goes back to idle.
    func skip() {
        guard isActive else { return }
        let wasFocus = kind == .focus
        finish(completed: false)
        if wasFocus { startBreak() }
    }

    /// Stops everything (logged as not completed).
    func stop() {
        guard isActive else { return }
        finish(completed: false)
        roundsCompleted = 0
    }

    // MARK: Internals

    private func begin(_ kind: FocusKind, minutes: Int) {
        self.kind = kind
        planned = TimeInterval(max(1, minutes) * 60)
        remaining = planned
        sessionStart = Date()
        runningSince = Date()
        activeBeforePause = 0
        status = .running
        startTicker()
        Log.timer.info("\(kind.rawValue, privacy: .public) started (\(minutes) min)")
        emit(.started(kind))
    }

    private func startTicker() {
        ticker?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func tick() {
        remaining = max(0, planned - activeSeconds)
        if remaining <= 0 { complete() }
    }

    private func complete() {
        let finishedKind = kind
        if finishedKind == .focus { roundsCompleted += 1 }
        finish(completed: true)
        if finishedKind == .focus && settings.autoStartBreaks {
            startBreak()
        }
    }

    private func finish(completed: Bool) {
        ticker?.invalidate()
        ticker = nil
        let session = FocusSession(kind: kind)
        session.start = sessionStart ?? Date()
        session.end = Date()
        session.plannedMinutes = Int(planned / 60)
        session.actualSeconds = min(activeSeconds, planned)
        session.completed = completed
        session.taskID = linkedTaskID
        session.taskTitle = linkedTaskTitle
        session.day = settings.dayClock.dayKey(for: session.start)
        // Don't log accidental starts under 10 seconds.
        if completed || session.actualSeconds >= 10 {
            context.insert(session)
            context.saveOrLog()
            logRevision += 1
        }

        let finishedKind = kind
        status = .idle
        remaining = 0
        runningSince = nil
        activeBeforePause = 0
        sessionStart = nil
        if finishedKind.isBreak { roundsCompleted = finishedKind == .longBreak ? 0 : roundsCompleted }
        Log.timer.info("\(finishedKind.rawValue, privacy: .public) finished completed=\(completed)")
        emit(.finished(finishedKind, completed: completed))
    }

    // MARK: Queries

    func sessions(onDay day: String) -> [FocusSession] {
        let d = FetchDescriptor<FocusSession>(predicate: #Predicate { $0.day == day },
                                              sortBy: [SortDescriptor(\.start, order: .reverse)])
        return (try? context.fetch(d)) ?? []
    }

    func focusMinutes(onDay day: String) -> Int {
        Int(sessions(onDay: day).filter { $0.kind == .focus }.reduce(0) { $0 + $1.actualSeconds } / 60)
    }

    static func format(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
