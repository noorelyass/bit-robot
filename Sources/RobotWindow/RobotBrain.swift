import AppKit
import RobotKit

/// The robot's behavior: turns events into animations and speech bubbles,
/// and enforces the "don't be annoying" rules:
/// - at most one unprompted bubble every 20 minutes (direct reactions are exempt)
/// - quiet hours: sleepy animation, no unprompted bubbles, bubbles only on interaction
/// - away (no input for 10+ min): don't stack bubbles; greet once on return
/// - focus mode: no non-urgent bubbles
@MainActor
final class RobotBrain {
    enum Urgency {
        /// A direct reaction to something you just did. Always shown.
        case reaction
        /// Something the robot brings up on its own. Rate limited.
        case unprompted
        /// Time-sensitive (due soon, event soon). Skips the rate limit, still respects quiet/away.
        case important
    }

    static let unpromptedGap: TimeInterval = 20 * 60
    static let idleChatterGap: TimeInterval = 45 * 60
    static let awayThreshold: TimeInterval = 10 * 60

    private let settings: AppSettings
    let robot: RobotController
    let bubbles: BubbleController
    private var picker: LinePicker

    private var lastUnprompted = Date.distantPast
    private var lastIdleChatter = Date()          // no chatter right after launch
    private var lastDragLine = Date.distantPast
    private var recentClicks: [Date] = []
    private(set) var isAway = false
    private var awaySince: Date?
    /// Unprompted things that happened while you were away (summarized on return).
    private(set) var missedWhileAway: [String] = []
    private var heartbeat: Timer?
    /// Set from the debug menu so the heartbeat doesn't undo a forced mode.
    private var modeOverridden = false

    private static let historyKey = "lines.history.v1"

    init(settings: AppSettings, robot: RobotController, bubbles: BubbleController) {
        self.settings = settings
        self.robot = robot
        self.bubbles = bubbles
        self.picker = LinePicker(library: .bundled, history: Self.loadHistory())

        bubbles.anchorProvider = { [weak robot] in
            guard let robot, let screen = robot.currentScreen else { return nil }
            return (robot.contentFrame, screen)
        }
        robot.onClick = { [weak self] in self?.robotClicked() }
        robot.onDragStart = { [weak self] in self?.dragStarted() }
        robot.onDrop = { [weak self] in self?.dropped() }
        robot.onMove = { [weak bubbles] in bubbles?.reposition() }
        robot.onVisibilityChange = { [weak self] in
            guard let self, self.robot.isRobotHidden else { return }
            self.bubbles.dismiss(animated: false)
        }

        scheduleHeartbeat(every: 20)
        beat()
    }

    // MARK: - Saying things

    /// Shows a line from the library if the rules allow it. Returns whether it was shown.
    @discardableResult
    func say(_ trigger: LineTrigger, context: [String: String] = [:], urgency: Urgency,
             action: (() -> Void)? = nil) -> Bool {
        let now = Date()
        guard !robot.isRobotHidden else { return false }

        if urgency != .reaction {
            if isAway {
                missedWhileAway.append(trigger.rawValue)
                return false
            }
            if isQuiet(at: now) { return false }
            if robot.animator.mode == .focus && urgency == .unprompted { return false }
            if urgency == .unprompted && now.timeIntervalSince(lastUnprompted) < Self.unpromptedGap { return false }
        }

        var ctx = context
        ctx["name"] = settings.displayName
        guard let line = picker.pick(trigger, sass: settings.sassLevel,
                                     dayKey: settings.dayClock.dayKey(for: now), context: ctx) else {
            return false
        }
        saveHistory()
        if urgency != .reaction { lastUnprompted = now }
        bubbles.show(line, action: action)
        return true
    }

    func react(_ reaction: RobotAnimator.Reaction) {
        robot.animator.play(reaction)
        robot.refresh()
    }

    /// Quiet hours for now; later phases add calendar events and Do Not Disturb.
    func isQuiet(at date: Date = Date()) -> Bool {
        settings.quietHours.contains(date)
    }

    // MARK: - Robot interactions

    private func robotClicked() {
        let now = Date()
        recentClicks = recentClicks.filter { now.timeIntervalSince($0) < 4 } + [now]

        if recentClicks.count >= 4 {
            recentClicks.removeAll()
            react(.sassy)
            say(.poked, urgency: .reaction)
            return
        }

        if isQuiet(at: now) {
            robot.animator.blinkNow()
            robot.refresh()
            let hour = Calendar.current.component(.hour, from: now)
            say(hour < 5 ? .lateNight : .bedtime, urgency: .reaction)
            return
        }

        react(.wave)
        if !bubbles.isShowing { say(.greeting, urgency: .reaction) }
    }

    private func dragStarted() {
        let now = Date()
        guard now.timeIntervalSince(lastDragLine) > 60, Double.random(in: 0..<1) < 0.4 else { return }
        lastDragLine = now
        say(.dragged, urgency: .reaction)
    }

    private func dropped() {
        guard !bubbles.isShowing, Double.random(in: 0..<1) < 0.2 else { return }
        say(.dropped, urgency: .reaction)
    }

    // MARK: - Heartbeat (idle detection, quiet hours, chatter)

    private func scheduleHeartbeat(every seconds: TimeInterval) {
        if let h = heartbeat, h.timeInterval == seconds { return }
        heartbeat?.invalidate()
        let t = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.beat() }
        }
        t.tolerance = seconds * 0.25
        RunLoop.main.add(t, forMode: .common)
        heartbeat = t
    }

    private func beat() {
        let now = Date()

        // Away detection: seconds since any keyboard/mouse input, system-wide.
        // Reading this doesn't need any permission.
        let anyInput = CGEventType(rawValue: ~0)!
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        if !isAway && idle >= Self.awayThreshold {
            isAway = true
            awaySince = now.addingTimeInterval(-idle)
            Log.ui.info("user away")
            scheduleHeartbeat(every: 5) // notice the return quickly
        } else if isAway && idle < 15 {
            isAway = false
            scheduleHeartbeat(every: 20)
            welcomeBack(awayFor: now.timeIntervalSince(awaySince ?? now))
        }

        // Quiet hours <-> sleepy.
        if !modeOverridden {
            let quiet = isQuiet(at: now)
            if quiet && robot.animator.mode == .normal {
                robot.animator.mode = .sleepy
                robot.refresh()
            } else if !quiet && robot.animator.mode == .sleepy {
                robot.animator.mode = .normal
                robot.refresh()
            }
        }

        // Occasional idle chatter, very rarely.
        if !isAway, robot.animator.mode == .normal,
           now.timeIntervalSince(lastIdleChatter) > Self.idleChatterGap,
           Double.random(in: 0..<1) < 0.1 {
            if say(.idleChatter, urgency: .unprompted) { lastIdleChatter = now }
        }
    }

    private func welcomeBack(awayFor seconds: TimeInterval) {
        Log.ui.info("user back after \(Int(seconds))s")
        defer { missedWhileAway.removeAll() }
        guard !isQuiet() else { return }
        react(.wave)
        say(.welcomeBack, context: ["minutes": "\(max(10, Int(seconds / 60)))"], urgency: .reaction)
    }

    // MARK: - Persistence

    private static func loadHistory() -> LineHistory {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let h = try? JSONDecoder().decode(LineHistory.self, from: data) else { return LineHistory() }
        return h
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(picker.history) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }

    // MARK: - Debug helpers (menu bar ▸ Debug in Debug builds)

    func debugSetMode(_ mode: RobotAnimator.Mode) {
        modeOverridden = mode != .normal
        robot.animator.mode = mode
        robot.refresh()
    }

    func debugSayRandom() {
        let triggers: [(LineTrigger, [String: String])] = [
            (.taskDone, ["task": "finish PA3 report"]), (.snoozedThird, ["task": "laundry"]),
            (.focusStart, [:]), (.focusEnd, [:]), (.habitStreak, ["habit": "gym", "n": "7"]),
            (.idleChatter, [:]), (.allTasksDone, [:]), (.eventSoon, ["event": "standup", "minutes": "10"]),
        ]
        let (trigger, ctx) = triggers.randomElement()!
        say(trigger, context: ctx, urgency: .reaction)
    }
}
