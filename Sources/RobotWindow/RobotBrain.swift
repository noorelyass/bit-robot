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

    let settings: AppSettings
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

    // Wired up by AppDelegate.
    weak var panel: PanelController?
    var quickAdd: (() -> Void)?
    private(set) var store: TaskStore?
    /// Deadline nudges already shown ("taskID|kind|day").
    private var nudged = Set<String>()
    private var worriedTimer: Timer?

    // Phase 4: focus + habits (see RobotBrain+Focus.swift)
    var focus: FocusController?
    var habits: HabitStore?
    var notifications: NotificationService?
    var sounds: ChiptunePlayer?
    var badge: FocusBadgeController?
    var summary: TodaySummary?
    var promptedHabits = Set<String>()
    var scheduledReminderIDs = Set<String>()
    var lastHabitDay = ""

    // Phase 6: calendar (see RobotBrain+Calendar.swift)
    var calendarService: CalendarService?
    var inMeeting = false
    var isPresenting = false
    var presentingManually = false
    var eventNudged = Set<String>()
    var scheduledEventIDs = Set<String>()

    // Phase 5: recaps
    var stats: StatsService?
    /// Hook for the AI recap (Phase 8): called with the recap when it's shown.
    var onRecapShown: ((RecapKind, Recap) -> Void)?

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

    /// Quiet for any reason: quiet hours, a calendar event, or screen sharing.
    /// (macOS Focus / Do Not Disturb already silences notifications system-wide.)
    func isQuiet(at date: Date = Date()) -> Bool {
        isInQuietHours(at: date) || isMeetingQuiet
    }

    /// Just the nightly quiet hours (these also make the robot sleepy).
    func isInQuietHours(at date: Date = Date()) -> Bool {
        settings.quietHours.contains(date)
    }

    // MARK: - Robot interactions

    private func robotClicked() {
        let now = Date()
        recentClicks = recentClicks.filter { now.timeIntervalSince($0) < 2.5 } + [now]

        if recentClicks.count >= 4 {
            recentClicks.removeAll()
            panel?.close()
            react(.sassy)
            say(.poked, urgency: .reaction)
            return
        }

        let wasOpen = panel?.isOpen ?? false
        panel?.toggle()
        guard !wasOpen else { return }

        if isInQuietHours(at: now) {
            robot.animator.blinkNow()
            robot.refresh()
            let hour = Calendar.current.component(.hour, from: now)
            say(hour < 5 ? .lateNight : .bedtime, urgency: .reaction)
            return
        }
        react(.wave)
        if panel == nil, !bubbles.isShowing { say(.greeting, urgency: .reaction) }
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
        calendarBeat(now: now)
        if !modeOverridden {
            let quiet = isInQuietHours(at: now)
            if quiet && robot.animator.mode == .normal {
                robot.animator.mode = .sleepy
                robot.refresh()
            } else if !quiet && robot.animator.mode == .sleepy {
                robot.animator.mode = .normal
                robot.refresh()
            }
        }

        store?.rolloverIfNeeded()
        store?.reloadIfStale()
        checkDeadlines(now: now)
        focusAndHabitsBeat(now: now)
        recapBeat(now: now)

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

    // MARK: - Tasks

    func attach(store: TaskStore) {
        self.store = store
        store.onEvent { [weak self] event in self?.handle(event) }
        robot.contextMenuProvider = { [weak self] menu in self?.buildContextMenu(menu) }
    }

    func openToday() {
        panel?.show(tab: .today)
    }

    private func handle(_ event: TaskStore.Event) {
        switch event {
        case .added:
            robot.animator.blinkNow()
            robot.refresh()
            if Double.random(in: 0..<1) < 0.5 { say(.taskAdded, urgency: .reaction) }
        case .completed(let task, let cleared):
            if cleared {
                react(.celebrateBig)
                say(.allTasksDone, urgency: .reaction)
            } else {
                react(.celebrate)
                say(.taskDone, context: ["task": Self.short(task.title)], urgency: .reaction)
            }
        case .snoozed(let task):
            if task.snoozeCount >= 3 {
                react(.sassy)
                say(.snoozedThird, context: ["task": Self.short(task.title)], urgency: .reaction)
            }
        case .rolledOver(let n):
            say(.rolledOver, context: ["n": "\(n)"], urgency: .unprompted) { [weak self] in self?.openToday() }
        case .uncompleted, .changed, .deleted:
            break
        }
    }

    /// High-priority tasks due within 30 minutes or overdue get one nudge each per day,
    /// with the worried animation.
    private func checkDeadlines(now: Date) {
        guard let store else { return }
        let clock = settings.dayClock
        let day = clock.dayKey(for: now)
        for task in store.todayOpen where task.priority == .high {
            let overdue = task.isOverdue(now: now, clock: clock)
            let soon = TaskTiming.isDueSoon(due: task.due, hasTime: task.hasDueTime, now: now, within: 30 * 60)
            guard overdue || soon else { continue }
            let key = "\(task.id)|\(overdue ? "overdue" : "soon")|\(day)"
            guard !nudged.contains(key) else { continue }

            var ctx = ["task": Self.short(task.title)]
            if soon, let due = task.due {
                ctx["minutes"] = "\(max(1, Int(due.timeIntervalSince(now) / 60)))"
            }
            if soon {
                notifications?.post(.due, id: "due-\(task.id)", title: "due soon: \(task.title)",
                                    body: "in \(ctx["minutes"] ?? "a few") min", payload: task.id.uuidString)
            }
            if say(overdue ? .overdueHighPriority : .dueSoon, context: ctx, urgency: .important,
                   action: { [weak self] in self?.openToday() }) {
                nudged.insert(key)
                showWorried(for: 90)
            }
            return // one nudge per heartbeat
        }
    }

    func showWorried(for seconds: TimeInterval) {
        guard robot.animator.mode == .normal else { return }
        robot.animator.mode = .worried
        robot.refresh()
        worriedTimer?.invalidate()
        worriedTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.robot.animator.mode == .worried else { return }
                self.robot.animator.mode = .normal
                self.robot.refresh()
            }
        }
    }

    /// Keeps task titles short enough for a bubble.
    static func short(_ title: String, max: Int = 28) -> String {
        title.count <= max ? title : String(title.prefix(max - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    private func buildContextMenu(_ menu: NSMenu) {
        menu.addItem(ClosureMenuItem("Quick Add…") { [weak self] in self?.quickAdd?() })
        menu.addItem(ClosureMenuItem("Open Today") { [weak self] in self?.openToday() })
        addFocusAndHabitItems(to: menu)
    }

    // MARK: - Recaps

    private static let lastDailyRecapKey = "recap.lastDaily"
    private static let lastWeeklyRecapKey = "recap.lastWeekly"

    /// Shows the daily recap once a day at the recap time, and the weekly one on
    /// the chosen weekday. Bubble + notification; clicking opens the card.
    private func recapBeat(now: Date) {
        guard let stats, !isQuiet(at: now), !isAway else { return }
        let cal = Calendar.current
        let minutes = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        guard minutes >= settings.recapMinutes else { return }
        let today = settings.dayClock.dayKey(for: now)
        let defaults = UserDefaults.standard

        if defaults.string(forKey: Self.lastDailyRecapKey) != today {
            defaults.set(today, forKey: Self.lastDailyRecapKey)
            let recap = stats.dailyRecap()
            notifications?.post(.recap, id: "recap-daily", title: "today's recap is ready",
                                body: recap.stats.map { "\($0.label): \($0.value)" }.joined(separator: " · "))
            say(.recapReady, urgency: .important) { [weak self] in self?.panel?.show(tab: .stats, overlay: .dailyRecap) }
            onRecapShown?(.daily, recap)
        } else if cal.component(.weekday, from: now) == settings.weeklyRecapWeekday,
                  defaults.string(forKey: Self.lastWeeklyRecapKey) != today {
            defaults.set(today, forKey: Self.lastWeeklyRecapKey)
            let recap = stats.weeklyRecap()
            notifications?.post(.recap, id: "recap-weekly", title: "your weekly recap is ready",
                                body: recap.stats.map { "\($0.label): \($0.value)" }.joined(separator: " · "))
            say(.weeklyRecapReady, urgency: .important) { [weak self] in self?.panel?.show(tab: .stats, overlay: .weeklyRecap) }
            onRecapShown?(.weekly, recap)
        }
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
