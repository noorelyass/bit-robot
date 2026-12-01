import AppKit
import RobotKit

/// Focus sessions and habits: robot modes, lines, sounds, notifications, reminders.
extension RobotBrain {

    func attach(focus: FocusController, habits: HabitStore, notifications: NotificationService,
                sounds: ChiptunePlayer, badge: FocusBadgeController, summary: TodaySummary) {
        self.focus = focus
        self.habits = habits
        self.notifications = notifications
        self.sounds = sounds
        self.badge = badge
        self.summary = summary

        notifications.isQuiet = { [weak self] in self?.isQuiet() ?? false }
        robot.onMove = { [weak self] in
            self?.bubbles.reposition()
            self?.badge?.reposition()
        }
        let previousVisibility = robot.onVisibilityChange
        robot.onVisibilityChange = { [weak self] in
            previousVisibility?()
            guard let self else { return }
            if self.robot.isRobotHidden { self.badge?.hide() } else { self.updateBadge() }
        }

        focus.onEvent { [weak self] in self?.handle(focusEvent: $0) }
        habits.onEvent { [weak self] in self?.handle(habitEvent: $0) }

        // Badge follows the timer.
        observeChanges { [weak self] in
            guard let self, let focus = self.focus else { return }
            _ = (focus.remaining, focus.status, focus.kind, focus.linkedTaskTitle)
            self.updateBadge()
            self.updateSummary()
        }
        // Summary badges (focus minutes, habits) follow the logs.
        observeChanges { [weak self] in
            guard let self, let focus = self.focus, let habits = self.habits else { return }
            _ = (focus.logRevision, habits.checkIns, habits.habits)
            self.updateSummary()
        }

        lastHabitDay = habits.todayKey
        rescheduleHabitReminders()
    }

    // MARK: Focus

    /// Start focus (idle), pause (running) or resume (paused). Used by the hotkey and menus.
    func toggleFocus() {
        guard let focus else { return }
        switch focus.status {
        case .idle: startFocus()
        case .running: focus.pause()
        case .paused: focus.resume()
        }
    }

    func startFocus(task: TodoTask? = nil, minutes: Int? = nil) {
        Task { await notifications?.requestAuthorization() }
        focus?.startFocus(task: task, minutes: minutes)
    }

    private func handle(focusEvent event: FocusController.Event) {
        switch event {
        case .started(let kind):
            if kind == .focus {
                setMode(.focus)
                sounds?.play(.focusStart)
                say(.focusStart, urgency: .reaction)
            } else {
                setMode(.onBreak)
            }
        case .finished(let kind, let completed):
            setMode(.normal)
            guard completed else { return }
            if kind == .focus {
                sounds?.play(.focusEnd)
                notifications?.post(.focus, id: "focus-end", title: "focus session done",
                                    body: "nice work. time for a break.")
                say(.focusEnd, urgency: .reaction) { [weak self] in self?.panel?.show(tab: .focus) }
            } else {
                sounds?.play(.breakEnd)
                notifications?.post(.focus, id: "break-end", title: "break's over",
                                    body: "ready for another round?")
                say(.breakEnd, urgency: .reaction) { [weak self] in self?.panel?.show(tab: .focus) }
            }
        case .paused, .resumed:
            break
        }
    }

    private func setMode(_ mode: RobotAnimator.Mode) {
        robot.animator.mode = mode
        robot.refresh()
    }

    func updateBadge() {
        guard let focus, let badge else { return }
        guard focus.isActive, !robot.isRobotHidden else {
            badge.hide()
            return
        }
        let label: String
        if focus.kind == .focus, let title = focus.linkedTaskTitle {
            label = Self.short(title, max: 20).lowercased()
        } else {
            label = focus.kind.label
        }
        let time = FocusController.format(focus.remaining)
        badge.update(text: focus.status == .paused ? "\(label) (paused)" : "\(label) \(time)",
                     progress: focus.progress)
    }

    // MARK: Habits

    private func handle(habitEvent event: HabitStore.Event) {
        switch event {
        case .checkedIn(let habit, let streak, let milestone):
            if let milestone {
                react(.celebrateBig)
                sounds?.play(.celebrate)
                say(.habitStreak, context: ["habit": habit.name.lowercased(), "n": "\(milestone)"], urgency: .reaction)
            } else {
                react(.celebrate)
                say(.habitCheckIn, context: ["habit": habit.name.lowercased(), "n": "\(streak.current)"], urgency: .reaction)
            }
            rescheduleHabitReminders()
        case .unchecked, .changed:
            rescheduleHabitReminders()
        }
    }

    /// One-off reminders at each habit's time, only while it's still pending.
    /// Rescheduled on check-in, edits, and at day reset.
    func rescheduleHabitReminders() {
        guard let habits, let notifications else { return }
        notifications.cancel(ids: Array(scheduledReminderIDs))
        scheduledReminderIDs.removeAll()
        let cal = Calendar.current
        let now = Date()
        for habit in habits.habits where habit.reminderEnabled {
            guard let todayAt = cal.date(bySettingHour: habit.reminderMinutes / 60,
                                         minute: habit.reminderMinutes % 60, second: 0, of: now) else { continue }
            var at = todayAt
            if !habits.isPending(habit) || todayAt <= now {
                at = cal.date(byAdding: .day, value: 1, to: todayAt) ?? todayAt
            }
            let id = "habit-\(habit.id)"
            notifications.schedule(.habit, id: id, title: "\(habit.icon) \(habit.name)",
                                   body: "did you \(habit.name.lowercased()) today?", at: at,
                                   payload: habit.id.uuidString)
            scheduledReminderIDs.insert(id)
        }
    }

    func focusAndHabitsBeat(now: Date) {
        guard let habits else { return }
        habits.reloadIfDayChanged()
        if habits.todayKey != lastHabitDay {
            lastHabitDay = habits.todayKey
            promptedHabits.removeAll()
            rescheduleHabitReminders()
        }
        promptHabitsIfNeeded(now: now)
    }

    /// In the evening, ask about one pending habit per day (rate limited like any
    /// unprompted bubble). Clicking the bubble checks it in.
    private func promptHabitsIfNeeded(now: Date) {
        guard let habits, focus?.isActive != true else { return }
        let hour = Calendar.current.component(.hour, from: now)
        guard hour >= 17 else { return }
        for habit in habits.habits where habits.isPending(habit) {
            let key = "\(habit.id)|\(habits.todayKey)"
            guard !promptedHabits.contains(key) else { continue }
            let shown = say(.habitPrompt, context: ["habit": habit.name.lowercased()], urgency: .unprompted) { [weak self] in
                guard let self, let habits = self.habits, !habits.isDone(habit) else { return }
                habits.toggleCheckIn(habit)
            }
            if shown { promptedHabits.insert(key) }
            return
        }
    }

    // MARK: Summary + menus

    func updateSummary() {
        guard let summary, let focus, let habits, let store else { return }
        var badges: [TodaySummary.Badge] = []
        if focus.isActive {
            badges.append(.init(id: "timer", text: FocusController.format(focus.remaining), icon: "timer",
                                color: .accentColor, help: focus.kind.label))
        } else {
            let minutes = focus.focusMinutes(onDay: store.todayKey)
            if minutes > 0 {
                badges.append(.init(id: "focus", text: "\(minutes)m", icon: "headphones", help: "Focused today"))
            }
        }
        if !habits.habits.isEmpty {
            badges.append(.init(id: "habits", text: "\(habits.doneTodayCount)/\(habits.habits.count)",
                                icon: "flame", help: "Habits checked in today"))
        }
        summary.badges = badges
    }

    func addFocusAndHabitItems(to menu: NSMenu) {
        if let focus {
            switch focus.status {
            case .idle:
                menu.addItem(ClosureMenuItem("Start Focus") { [weak self] in self?.startFocus() })
            case .running:
                menu.addItem(ClosureMenuItem("Pause Focus") { [weak self] in self?.focus?.pause() })
                menu.addItem(ClosureMenuItem("End Session") { [weak self] in self?.focus?.stop() })
            case .paused:
                menu.addItem(ClosureMenuItem("Resume Focus") { [weak self] in self?.focus?.resume() })
                menu.addItem(ClosureMenuItem("End Session") { [weak self] in self?.focus?.stop() })
            }
        }
        if let habits, !habits.habits.isEmpty {
            let sub = NSMenu()
            for habit in habits.habits {
                let item = ClosureMenuItem("\(habit.icon) \(habit.name)") { [weak habits] in habits?.toggleCheckIn(habit) }
                item.state = habits.isDone(habit) ? .on : .off
                sub.addItem(item)
            }
            let parent = NSMenuItem(title: "Check In", action: nil, keyEquivalent: "")
            parent.submenu = sub
            menu.addItem(parent)
        }
    }
}
