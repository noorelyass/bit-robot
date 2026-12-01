import SwiftUI
import RobotKit

/// Inline editor shown over the Today list.
struct TaskEditor: View {
    @Environment(TaskStore.self) private var store
    let task: TodoTask
    let done: () -> Void

    @State private var title = ""
    @State private var notes = ""
    @State private var priority = TaskPriority.none
    @State private var hasDue = false
    @State private var hasTime = false
    @State private var due = Date()
    @State private var tags = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PixelText(text: "edit task", scale: 2)
                Spacer()
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }

            TextField("Title", text: $title).textFieldStyle(.roundedBorder)
            TextField("Notes", text: $notes, axis: .vertical)
                .lineLimit(3...6)
                .textFieldStyle(.roundedBorder)

            Picker("Priority", selection: $priority) {
                Text("None").tag(TaskPriority.none)
                Text("High").tag(TaskPriority.high)
                Text("Med").tag(TaskPriority.medium)
                Text("Low").tag(TaskPriority.low)
            }
            .pickerStyle(.segmented)

            Toggle("Due date", isOn: $hasDue)
            if hasDue {
                HStack {
                    DatePicker("Date", selection: $due, displayedComponents: .date).labelsHidden()
                    Toggle("Time", isOn: $hasTime)
                    if hasTime {
                        DatePicker("Time", selection: $due, displayedComponents: .hourAndMinute).labelsHidden()
                    }
                }
            }

            TextField("Tags (space separated)", text: $tags).textFieldStyle(.roundedBorder)

            if task.rolloverCount > 0 || task.snoozeCount > 0 {
                Text("rolled over \(task.rolloverCount)× · snoozed \(task.snoozeCount)×")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Spacer()
            Button(role: .destructive) {
                store.delete(task)
                done()
            } label: {
                Label("Delete task", systemImage: "trash")
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial)
        .onAppear(perform: load)
    }

    private func load() {
        title = task.title
        notes = task.notes
        priority = task.priority
        hasDue = task.due != nil
        hasTime = task.hasDueTime
        due = task.due ?? Date()
        tags = task.tags.joined(separator: " ")
    }

    private func save() {
        let cal = store.clock.calendar
        store.update(task) { t in
            t.title = title.trimmingCharacters(in: .whitespaces).isEmpty ? t.title : title
            t.notes = notes
            t.priority = priority
            if hasDue {
                t.hasDueTime = hasTime
                t.due = hasTime ? cal.date(bySetting: .second, value: 0, of: due) : cal.startOfDay(for: due)
            } else {
                t.due = nil
                t.hasDueTime = false
            }
            t.tags = tags.split(whereSeparator: { $0 == " " || $0 == "," })
                .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "#")) }
                .filter { !$0.isEmpty }
        }
        done()
    }
}

/// Small date picker for "Snooze → Pick a date".
struct SnoozeDatePicker: View {
    @Environment(TaskStore.self) private var store
    let task: TodoTask
    let done: () -> Void
    @State private var date = Calendar.current.date(byAdding: .day, value: 2, to: Date()) ?? Date()

    var body: some View {
        VStack(spacing: 10) {
            PixelText(text: "snooze until", scale: 2)
            Text(task.title).font(.callout).lineLimit(1).foregroundStyle(.secondary)
            DatePicker("", selection: $date, in: Date()..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
            HStack {
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                Button("Snooze") {
                    store.snooze(task, .date(date))
                    done()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
    }
}
