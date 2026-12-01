import Foundation
import AppKit
import Observation
import RobotKit

/// The optional AI brain: chat with tools, plan my day, messy quick-add parsing,
/// and recaps in the robot's voice. Everything else in the app works without it.
@MainActor
@Observable
final class AIService {
    // MARK: Chat state

    enum ChatItem: Identifiable {
        case user(id: UUID, text: String)
        case robot(id: UUID, text: String)
        case action(PendingAction)
        case note(id: UUID, text: String)

        var id: UUID {
            switch self {
            case .user(let id, _), .robot(let id, _), .note(let id, _): return id
            case .action(let a): return a.id
            }
        }
    }

    @MainActor
    @Observable
    final class PendingAction: Identifiable {
        enum State { case waiting, approved, declined }
        let id = UUID()
        let summary: String
        var state: State = .waiting
        @ObservationIgnored var continuation: CheckedContinuation<Bool, Never>?

        init(summary: String) { self.summary = summary }

        func decide(_ approve: Bool) {
            guard state == .waiting else { return }
            state = approve ? .approved : .declined
            continuation?.resume(returning: approve)
            continuation = nil
        }
    }

    struct DayPlan: Equatable {
        struct Item: Equatable { let taskID: UUID; let title: String; let reason: String }
        struct Block: Equatable { let start: String; let end: String; let label: String; let taskID: UUID? }
        var order: [Item]
        var blocks: [Block]
        var note: String
    }

    private(set) var chat: [ChatItem] = []
    private(set) var isThinking = false
    private(set) var plan: DayPlan?
    private(set) var planning = false
    private(set) var planError: String?
    /// Estimated spend this month in USD.
    private(set) var monthSpend: Double = 0

    @ObservationIgnored private var history: [JSONValue] = []
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let tasks: TaskStore
    @ObservationIgnored private let habits: HabitStore
    @ObservationIgnored private let focus: FocusController
    @ObservationIgnored private let calendar: CalendarService
    @ObservationIgnored private let stats: StatsService
    /// Starts a focus session (wired to the brain so the robot reacts).
    @ObservationIgnored var startFocus: ((TodoTask?, Int?) -> Void)?

    init(settings: AppSettings, tasks: TaskStore, habits: HabitStore, focus: FocusController,
         calendar: CalendarService, stats: StatsService) {
        self.settings = settings
        self.tasks = tasks
        self.habits = habits
        self.focus = focus
        self.calendar = calendar
        self.stats = stats
        monthSpend = UserDefaults.standard.double(forKey: Self.spendKey())
        Self.installPersonalityFile()
    }

    var hasKey: Bool { KeychainService.has(.anthropicKey) }
    var isConfigured: Bool { hasKey }
    var overBudget: Bool { settings.aiMonthlyBudget > 0 && monthSpend >= settings.aiMonthlyBudget }

    private func client() -> ClaudeClient? {
        KeychainService.read(.anthropicKey).map(ClaudeClient.init(apiKey:))
    }

    func saveKey(_ key: String) { KeychainService.save(key, for: .anthropicKey) }
    func removeKey() { KeychainService.delete(.anthropicKey) }

    // MARK: Personality (editable file)

    static var personalityURL: URL { Persistence.directory.appendingPathComponent("personality.md") }

    /// Copies the bundled default to Application Support so it can be edited.
    static func installPersonalityFile() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: personalityURL.path),
              let bundled = Bundle.main.url(forResource: "personality", withExtension: "md") else { return }
        try? fm.createDirectory(at: Persistence.directory, withIntermediateDirectories: true)
        try? fm.copyItem(at: bundled, to: personalityURL)
    }

    static func openPersonalityFile() {
        installPersonalityFile()
        NSWorkspace.shared.open(personalityURL)
    }

    private var personality: String {
        let raw = (try? String(contentsOf: Self.personalityURL, encoding: .utf8))
            ?? Bundle.main.url(forResource: "personality", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            ?? "You are {name}, a playful pixel robot."
        return raw.replacingOccurrences(of: "{name}", with: settings.displayName)
            .replacingOccurrences(of: "{sass}", with: "\(settings.sassLevel)")
    }

    // MARK: Context summary (compact, never the whole database)

    private func shortID(_ id: UUID) -> String { String(id.uuidString.prefix(8)).lowercased() }

    private func task(forShortID s: String) -> TodoTask? {
        let key = s.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
        guard !key.isEmpty else { return nil }
        return tasks.allTasks().first { $0.id.uuidString.lowercased().hasPrefix(key) }
    }

    func contextSummary(now: Date = Date()) -> String {
        let clock = settings.dayClock
        var lines: [String] = []
        lines.append("now: \(now.formatted(date: .complete, time: .shortened)) (today is \(clock.dayKey(for: now)); the day resets at \(String(format: "%d:%02d", settings.dayResetMinutes / 60, settings.dayResetMinutes % 60)))")

        func describe(_ t: TodoTask) -> String {
            var parts = ["[\(shortID(t.id))] \(t.title)"]
            if t.priority != .none { parts.append("priority \(t.priority.label.lowercased())") }
            if let due = t.due { parts.append("due \(DueFormatter.label(due: due, hasTime: t.hasDueTime, clock: clock, now: now))") }
            if t.isOverdue(now: now, clock: clock) { parts.append("OVERDUE") }
            if t.rolloverCount > 0 { parts.append("rolled over \(t.rolloverCount)x") }
            if t.snoozeCount > 0 { parts.append("snoozed \(t.snoozeCount)x") }
            if !t.tags.isEmpty { parts.append(t.tags.map { "#\($0)" }.joined(separator: " ")) }
            return "- " + parts.joined(separator: " · ")
        }

        lines.append("\ntoday's open tasks (\(tasks.todayOpen.count)):")
        lines += tasks.todayOpen.prefix(25).map(describe)
        if !tasks.doneToday.isEmpty {
            lines.append("\ndone today: " + tasks.doneToday.prefix(15).map(\.title).joined(separator: "; "))
        }
        let upcoming = tasks.upcoming.flatMap { g in g.tasks.prefix(5) }
        if !upcoming.isEmpty {
            lines.append("\nupcoming (next 7 days):")
            lines += upcoming.prefix(15).map(describe)
        }

        if !habits.habits.isEmpty {
            lines.append("\nhabits:")
            for h in habits.habits {
                let s = habits.streak(h)
                lines.append("- \(h.name) (\(h.frequencyLabel)): \(habits.isDone(h) ? "done today" : "not yet today"), streak \(s.current) \(s.unit)s")
            }
        }

        let minutes = focus.focusMinutes(onDay: tasks.todayKey)
        var focusLine = "\nfocus today: \(minutes) min"
        if focus.isActive {
            focusLine += "; \(focus.kind.label) running, \(FocusController.format(focus.remaining)) left"
            if let t = focus.linkedTaskTitle { focusLine += " on \"\(t)\"" }
        }
        lines.append(focusLine)

        let events = calendar.events.filter { !$0.isAllDay && $0.end > now && Calendar.current.isDate($0.start, inSameDayAs: now) }
        if !events.isEmpty {
            lines.append("\ncalendar today:")
            for e in events.prefix(10) {
                lines.append("- \(e.start.formatted(date: .omitted, time: .shortened))–\(e.end.formatted(date: .omitted, time: .shortened)) \(e.title)")
            }
        } else if calendar.access == .granted {
            lines.append("\ncalendar today: nothing else scheduled")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Usage tracking (soft monthly budget)

    private static func spendKey(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return String(format: "ai.spend.%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    /// $ per million tokens (input, output). Unknown models use Sonnet pricing.
    private static func price(for model: String) -> (Double, Double) {
        if model.contains("haiku") { return (0.10, 0.50) }
        if model.contains("opus") { return (4, 20) }
        if model.contains("fable") || model.contains("mythos") { return (8, 40) }
        return (2, 10)
    }

    private func record(_ turn: ClaudeClient.Turn) {
        let p = Self.price(for: turn.model ?? settings.aiModel)
        monthSpend += Double(turn.inputTokens) / 1_000_000 * p.0 + Double(turn.outputTokens) / 1_000_000 * p.1
        UserDefaults.standard.set(monthSpend, forKey: Self.spendKey())
    }

    // MARK: Chat

    private var tools: [JSONValue] {
        func tool(_ name: String, _ description: String, _ props: [String: JSONValue], _ required: [String]) -> JSONValue {
            .object([
                "name": .string(name),
                "description": .string(description),
                "strict": .bool(true),
                "eager_input_streaming": .bool(true),
                "input_schema": .object([
                    "type": .string("object"),
                    "properties": .object(props),
                    "required": .array(required.map(JSONValue.string)),
                    "additionalProperties": .bool(false),
                ]),
            ])
        }
        func str(_ d: String) -> JSONValue { .object(["type": .string("string"), "description": .string(d)]) }
        return [
            tool("add_task",
                 "Add a to-do. Write it in quick-add syntax: the title, then optional date/time words (today, tmr, fri, next week, dec 5, 5pm), priority !1 high / !2 medium / !3 low, and #tags. Example: \"finish essay tmr 5pm !1 #school\". Runs immediately.",
                 ["text": str("The task in quick-add syntax.")], ["text"]),
            tool("complete_task", "Mark a task done. The user confirms first.",
                 ["task_id": str("The task's short id from the summary, e.g. a1b2c3d4.")], ["task_id"]),
            tool("reschedule_task",
                 "Move a task to another day/time. The user confirms first.",
                 ["task_id": str("The task's short id."),
                  "when": str("New date/time in quick-add words, e.g. \"tmr\", \"fri 2pm\", \"dec 5\".")],
                 ["task_id", "when"]),
            tool("start_focus", "Start a focus session, optionally on a task. The user confirms first.",
                 ["task_id": str("Short id of the task to focus on, or an empty string for none."),
                  "minutes": .object(["type": .string("integer"), "description": .string("Session length in minutes, 0 for the default.")])],
                 ["task_id", "minutes"]),
        ]
    }

    func clearChat() {
        chat = []
        history = []
    }

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isThinking else { return }
        guard let client = client() else {
            chat.append(.note(id: UUID(), text: "add an Anthropic API key in Settings to chat with me."))
            return
        }
        chat.append(.user(id: UUID(), text: trimmed))
        history.append(ClaudeBody.message("user", .string(trimmed)))
        Task { await runChat(client: client) }
    }

    private func runChat(client: ClaudeClient) async {
        isThinking = true
        defer { isThinking = false }
        for _ in 0..<8 { // safety cap on tool round-trips
            let replyID = UUID()
            var replyShown = false
            let system = [personality, "Current context:\n" + contextSummary()]
            let body = ClaudeBody.request(model: settings.aiModel, maxTokens: 16000, effort: "low",
                                          system: system, messages: history, tools: tools)
            let turn: ClaudeClient.Turn
            do {
                turn = try await client.stream(body) { [weak self] event in
                    guard let self, case .text(let t) = event else { return }
                    if replyShown {
                        self.replace(replyID, with: .robot(id: replyID, text: t))
                    } else {
                        replyShown = true
                        self.chat.append(.robot(id: replyID, text: t))
                    }
                }
            } catch {
                chat.append(.note(id: UUID(), text: Self.inCharacterError(error)))
                // Drop the unanswered user turn so the next message starts cleanly.
                if history.last?["role"]?.string == "user" { history.removeLast() }
                return
            }
            record(turn)
            history.append(ClaudeBody.message("assistant", .array(turn.content)))

            if turn.stopReason == "refusal" {
                chat.append(.note(id: UUID(), text: "i can't help with that one. ask me something else?"))
                return
            }
            guard turn.stopReason == "tool_use", !turn.toolUses.isEmpty else {
                if !replyShown && turn.text.isEmpty {
                    chat.append(.robot(id: replyID, text: "…"))
                }
                return
            }

            // Run tools. All results go back together in one user message.
            var results: [JSONValue] = []
            for use in turn.toolUses {
                let id = use["id"]?.string ?? ""
                let (output, isError) = turn.invalidToolInputs.contains(id)
                    ? ("INVALID_JSON: the tool input could not be parsed. Call the tool again.", true)
                    : await runTool(use)
                var r: [String: JSONValue] = [
                    "type": .string("tool_result"),
                    "tool_use_id": .string(id),
                    "content": .string(output),
                ]
                if isError { r["is_error"] = .bool(true) }
                results.append(.object(r))
            }
            history.append(ClaudeBody.message("user", .array(results)))
        }
    }

    private func replace(_ id: UUID, with item: ChatItem) {
        if let i = chat.firstIndex(where: { $0.id == id }) { chat[i] = item }
    }

    /// Executes one tool call. Anything except adding a task waits for a confirm tap.
    private func runTool(_ use: JSONValue) async -> (String, Bool) {
        let input = use["input"] ?? .object([:])
        switch use["name"]?.string {
        case "add_task":
            guard let text = input["text"]?.string, !text.isEmpty, let task = tasks.add(text: text) else {
                return ("missing task text", true)
            }
            chat.append(.note(id: UUID(), text: "added \"\(task.title)\""))
            return ("added [\(shortID(task.id))] \(task.title)", false)

        case "complete_task":
            guard let task = task(forShortID: input["task_id"]?.string ?? "") else { return ("no task with that id", true) }
            guard await confirm("mark \"\(task.title)\" done") else { return ("the user declined", false) }
            if !task.isCompleted { tasks.toggleComplete(task) }
            return ("done", false)

        case "reschedule_task":
            guard let task = task(forShortID: input["task_id"]?.string ?? "") else { return ("no task with that id", true) }
            let when = input["when"]?.string ?? ""
            let parsed = tasks.parser.parse("x " + when, now: Date())
            guard let due = parsed.due else { return ("couldn't understand the date \"\(when)\"", true) }
            let label = DueFormatter.label(due: due, hasTime: parsed.hasTime, clock: settings.dayClock)
            guard await confirm("move \"\(task.title)\" to \(label)") else { return ("the user declined", false) }
            tasks.update(task) {
                $0.due = due
                $0.hasDueTime = parsed.hasTime
            }
            return ("rescheduled to \(label)", false)

        case "start_focus":
            let id = input["task_id"]?.string ?? ""
            let task = id.isEmpty ? nil : self.task(forShortID: id)
            let minutes = Int(input["minutes"]?.number ?? 0)
            let what = task.map { "on \"\($0.title)\"" } ?? ""
            let length = minutes > 0 ? "\(minutes) min" : "\(settings.focusMinutes) min"
            guard await confirm("start a \(length) focus session \(what)") else { return ("the user declined", false) }
            startFocus?(task, minutes > 0 ? minutes : nil)
            return ("focus started", false)

        default:
            return ("unknown tool", true)
        }
    }

    private func confirm(_ summary: String) async -> Bool {
        let action = PendingAction(summary: summary)
        chat.append(.action(action))
        return await withCheckedContinuation { continuation in
            action.continuation = continuation
        }
    }

    static func inCharacterError(_ error: Error) -> String {
        let line = LineLibrary.bundled.tiers[.brainError]?.sweet.randomElement() ?? "my brain's buffering, try again?"
        return "\(line) (\(error.localizedDescription))"
    }

    // MARK: Plan my day

    func planMyDay() {
        guard let client = client(), !planning else { return }
        planning = true
        planError = nil
        plan = nil
        Task {
            defer { planning = false }
            let schema: JSONValue = .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "required": .array(["order", "focus_blocks", "note"].map(JSONValue.string)),
                "properties": .object([
                    "order": .object([
                        "type": .string("array"),
                        "items": .object([
                            "type": .string("object"),
                            "additionalProperties": .bool(false),
                            "required": .array(["task_id", "reason"].map(JSONValue.string)),
                            "properties": .object([
                                "task_id": .object(["type": .string("string")]),
                                "reason": .object(["type": .string("string")]),
                            ]),
                        ]),
                    ]),
                    "focus_blocks": .object([
                        "type": .string("array"),
                        "items": .object([
                            "type": .string("object"),
                            "additionalProperties": .bool(false),
                            "required": .array(["start", "end", "label", "task_id"].map(JSONValue.string)),
                            "properties": .object([
                                "start": .object(["type": .string("string"), "description": .string("HH:mm, 24h")]),
                                "end": .object(["type": .string("string"), "description": .string("HH:mm, 24h")]),
                                "label": .object(["type": .string("string")]),
                                "task_id": .object(["type": .string("string"), "description": .string("short id or empty")]),
                            ]),
                        ]),
                    ]),
                    "note": .object(["type": .string("string"), "description": .string("one or two short sentences in your voice")]),
                ]),
            ])
            let ask = """
            plan the rest of my day. order today's open tasks (use their short ids) by what to do first, \
            considering priorities, due times and overdue items. suggest focus blocks that fit in the gaps \
            between calendar events, starting no earlier than now, each ideally \(settings.focusMinutes) to 90 minutes. \
            give a one-line reason per task.
            """
            let body = ClaudeBody.request(model: settings.aiModel, maxTokens: 16000, effort: "medium",
                                          system: [personality, "Current context:\n" + contextSummary()],
                                          messages: [ClaudeBody.message("user", .string(ask))],
                                          format: ClaudeBody.jsonSchema(schema))
            do {
                let turn = try await client.send(body)
                record(turn)
                guard turn.stopReason != "refusal" else {
                    planError = "i couldn't make a plan for that. try again?"
                    return
                }
                let json = try JSONValue.parse(Data(turn.text.utf8))
                let order: [DayPlan.Item] = (json["order"]?.array ?? []).compactMap { item in
                    guard let t = task(forShortID: item["task_id"]?.string ?? "") else { return nil }
                    return .init(taskID: t.id, title: t.title, reason: item["reason"]?.string ?? "")
                }
                let blocks: [DayPlan.Block] = (json["focus_blocks"]?.array ?? []).map { b in
                    .init(start: b["start"]?.string ?? "", end: b["end"]?.string ?? "",
                          label: b["label"]?.string ?? "focus", taskID: task(forShortID: b["task_id"]?.string ?? "")?.id)
                }
                plan = DayPlan(order: order, blocks: blocks, note: json["note"]?.string ?? "")
            } catch {
                planError = Self.inCharacterError(error)
            }
        }
    }

    /// Applies an approved plan: reorders today's tasks and gives tasks in focus
    /// blocks a start time if they don't have one.
    func applyPlan() {
        guard let plan else { return }
        let ids = plan.order.map(\.taskID)
        tasks.applyRemoteChanges {
            for (i, id) in ids.enumerated() {
                if let t = tasks.task(id: id) {
                    t.sortOrder = Double(i)
                    t.updatedAt = Date()
                    t.needsPush = true
                }
            }
        }
        let cal = Calendar.current
        for block in plan.blocks {
            guard let id = block.taskID, let t = tasks.task(id: id), !t.hasDueTime else { continue }
            let parts = block.start.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, let start = cal.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date()) else { continue }
            tasks.update(t) {
                $0.due = start
                $0.hasDueTime = true
            }
        }
        self.plan = nil
    }

    func discardPlan() { plan = nil }

    // MARK: Messy quick-add fallback

    /// If local parsing found nothing but the text looks like it has a date/priority
    /// in it, ask Claude and update the task in the background. The task is added
    /// immediately with the local result, so quick add stays instant.
    func refineIfMessy(_ task: TodoTask, original: String) {
        guard settings.aiParseFallback, let client = client(), !overBudget else { return }
        let parsed = tasks.parser.parse(original, now: Date())
        guard !parsed.hasMetadata, Self.looksMessy(original) else { return }
        let schema: JSONValue = .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "required": .array(["title", "priority", "due_date", "due_time", "tags"].map(JSONValue.string)),
            "properties": .object([
                "title": .object(["type": .string("string")]),
                "priority": .object(["type": .string("string"), "enum": .array(["none", "high", "medium", "low"].map(JSONValue.string))]),
                "due_date": .object(["type": .string("string"), "description": .string("yyyy-MM-dd or empty")]),
                "due_time": .object(["type": .string("string"), "description": .string("HH:mm 24h or empty")]),
                "tags": .object(["type": .string("array"), "items": .object(["type": .string("string")])]),
            ]),
        ])
        let now = Date()
        let prompt = """
        today is \(now.formatted(date: .complete, time: .shortened)). extract a to-do from this text. \
        keep the title short and in the user's words, without the date/time/priority parts. \
        only set a priority or date if the text clearly implies one.
        text: \(original)
        """
        let body = ClaudeBody.request(model: settings.aiModel, maxTokens: 4000, effort: "low",
                                      system: ["You turn messy to-do text into structured fields."],
                                      messages: [ClaudeBody.message("user", .string(prompt))],
                                      format: ClaudeBody.jsonSchema(schema))
        Task {
            do {
                let turn = try await client.send(body)
                record(turn)
                guard turn.stopReason != "refusal" else { return }
                let json = try JSONValue.parse(Data(turn.text.utf8))
                let cal = settings.dayClock.calendar
                var due: Date?
                var hasTime = false
                if let d = json["due_date"]?.string, let day = DayKey.date(d, calendar: cal) {
                    due = day
                    let t = (json["due_time"]?.string ?? "").split(separator: ":").compactMap { Int($0) }
                    if t.count == 2 {
                        due = cal.date(bySettingHour: t[0], minute: t[1], second: 0, of: day)
                        hasTime = true
                    }
                }
                let priority = TaskPriority(key: json["priority"]?.string ?? "none") ?? .none
                let title = json["title"]?.string ?? task.title
                guard due != nil || priority != .none else { return }
                tasks.update(task) {
                    $0.title = title.isEmpty ? $0.title : title
                    $0.priority = priority
                    if let due { $0.due = due; $0.hasDueTime = hasTime }
                    $0.tags = Array(Set($0.tags + (json["tags"]?.array ?? []).compactMap(\.string)))
                }
                Log.ai.info("refined a messy quick add")
            } catch {
                Log.ai.error("parse fallback failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    static func looksMessy(_ text: String) -> Bool {
        let t = text.lowercased()
        let hints = ["morning", "afternoon", "evening", "night", "weekend", "end of", "eod", "eow", "before", "after",
                     "by ", "until", "next ", "this ", "asap", "urgent", "important", "o'clock", "week", "month",
                     "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        return hints.contains { t.contains($0) } || t.contains(where: \.isNumber)
    }

    // MARK: Recaps in the robot's voice

    func writeRecap(_ kind: RecapKind) {
        guard settings.aiRecaps, let client = client(), !overBudget else { return }
        let recap = kind == .daily ? stats.dailyRecap() : stats.weeklyRecap()
        let key = stats.recapKey(kind == .daily ? .daily : .weekly)
        guard stats.aiRecaps[key] == nil, !stats.aiRecapLoading.contains(key) else { return }
        stats.aiRecapLoading.insert(key)
        let ask = """
        write my \(kind == .daily ? "end-of-day" : "weekly") recap in your voice: two to four short sentences. \
        celebrate real wins, mention what's rolling over without guilt, end with something encouraging. \
        use only these numbers:
        \(recap.plainText)
        """
        let body = ClaudeBody.request(model: settings.aiModel, maxTokens: 4000, effort: "low",
                                      system: [personality],
                                      messages: [ClaudeBody.message("user", .string(ask))])
        Task {
            defer { stats.aiRecapLoading.remove(key) }
            do {
                let turn = try await client.send(body)
                record(turn)
                if turn.stopReason != "refusal", !turn.text.isEmpty {
                    stats.aiRecaps[key] = turn.text.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } catch {
                Log.ai.error("recap failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
