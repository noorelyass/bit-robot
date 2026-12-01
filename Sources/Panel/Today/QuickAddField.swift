import SwiftUI
import RobotKit

/// Text field with live natural-language parsing preview.
struct QuickAddField: View {
    @Environment(TaskStore.self) private var store
    @Environment(AIService.self) private var ai
    var autoFocus = false
    var onAdded: ((TodoTask) -> Void)?

    @State private var text = ""
    @FocusState private var focused: Bool

    private var parsed: QuickAddParser.Result? {
        let t = text.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : store.parser.parse(t, now: Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(.tint)
                TextField("add a task… try \"essay tmr 5pm !1 #school\"", text: $text)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit(submit)
                    .accessibilityLabel("Quick add task")
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? AnyShapeStyle(.tint.opacity(0.6)) : AnyShapeStyle(.clear)))

            if let parsed, parsed.hasMetadata {
                ParsePreview(result: parsed, clock: store.clock)
                    .padding(.leading, 4)
            }
        }
        .onAppear {
            if autoFocus { focused = true }
        }
    }

    private func submit() {
        let original = text
        guard let task = store.add(text: original) else { return }
        ai.refineIfMessy(task, original: original)
        text = ""
        onAdded?(task)
    }
}

/// Chips showing what the parser understood.
struct ParsePreview: View {
    let result: QuickAddParser.Result
    let clock: DayClock

    var body: some View {
        HStack(spacing: 4) {
            if let due = result.due {
                Chip(text: DueFormatter.label(due: due, hasTime: result.hasTime, clock: clock),
                     systemImage: "calendar", color: .accentColor)
            }
            if result.priority != .none {
                Chip(text: result.priority.label.lowercased(), systemImage: "flag.fill", color: result.priority.color)
            }
            ForEach(result.tags, id: \.self) { tag in
                Chip(text: "#\(tag)")
            }
            Text("→ \"\(result.title)\"")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }
}

enum DueFormatter {
    /// "5:00 pm", "tmr 9:00 am", "fri", "dec 12".
    static func label(due: Date, hasTime: Bool, clock: DayClock, now: Date = Date()) -> String {
        let cal = clock.calendar
        let today = clock.dayKey(for: now)
        let key = TaskTiming.dayKey(due: due, hasTime: hasTime, clock: clock)
        let time: String = {
            let f = DateFormatter()
            f.calendar = cal
            f.dateFormat = cal.component(.minute, from: due) == 0 ? "h a" : "h:mm a"
            return f.string(from: due).lowercased()
        }()

        let dayPart: String
        if key == today {
            dayPart = hasTime ? "" : "today"
        } else if key == DayKey.adding(1, to: today, calendar: cal) {
            dayPart = "tmr"
        } else if key == DayKey.adding(-1, to: today, calendar: cal) {
            dayPart = "yesterday"
        } else if key > today && key <= DayKey.adding(6, to: today, calendar: cal) {
            let f = DateFormatter()
            f.dateFormat = "EEE"
            dayPart = f.string(from: due).lowercased()
        } else {
            let f = DateFormatter()
            f.dateFormat = "MMM d"
            dayPart = f.string(from: due).lowercased()
        }
        if !hasTime { return dayPart }
        return dayPart.isEmpty ? time : "\(dayPart) \(time)"
    }
}
