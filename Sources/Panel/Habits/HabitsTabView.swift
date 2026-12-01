import SwiftUI
import RobotKit

struct HabitsTabView: View {
    @Environment(HabitStore.self) private var habits
    @State private var editing: Habit?
    @State private var adding = false

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                PixelSectionHeader(title: "today", trailing: habits.habits.isEmpty ? nil : "\(habits.doneTodayCount)/\(habits.habits.count) done")
                Button {
                    adding = true
                } label: {
                    Label("New habit", systemImage: "plus")
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 12)

            if habits.habits.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Text("no habits yet").font(.headline)
                    Text("add one and i'll keep track of the streak.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("Add a habit") { adding = true }.buttonStyle(.borderedProminent)
                    Spacer()
                }
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(habits.habits) { habit in
                            HabitCard(habit: habit, onEdit: { editing = habit })
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
            }
        }
        .padding(.top, 8)
        .overlay {
            if adding {
                HabitEditor(habit: nil) { adding = false }
            } else if let editing {
                HabitEditor(habit: editing) { self.editing = nil }
            }
        }
    }
}

struct HabitCard: View {
    @Environment(HabitStore.self) private var habits
    let habit: Habit
    let onEdit: () -> Void

    var body: some View {
        let done = habits.isDone(habit)
        let streak = habits.streak(habit)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(habit.icon).font(.title2)
                VStack(alignment: .leading, spacing: 1) {
                    Text(habit.name).font(.body.weight(.medium))
                    HStack(spacing: 6) {
                        Text(habit.frequencyLabel)
                        if habit.timesPerWeek > 0 {
                            Text("· \(habits.countThisWeek(habit))/\(habit.timesPerWeek) this week")
                        }
                        if habit.reminderEnabled {
                            Image(systemName: "bell").help("Reminder on")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("🔥 \(streak.current)").font(.callout.monospacedDigit())
                    Text("best \(streak.longest) \(streak.unit)\(streak.longest == 1 ? "" : "s")")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .help("Current streak in \(streak.unit)s")
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { habits.toggleCheckIn(habit) }
                } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(done ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(done ? "Undo check-in" : "Check in")
            }
            HabitHeatmap(habit: habit)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.4)))
        .contextMenu {
            Button(done ? "Undo Today's Check-in" : "Check In Today") { habits.toggleCheckIn(habit) }
            Button("Edit…", action: onEdit)
            Divider()
            Button("Archive", role: .destructive) { habits.archive(habit) }
        }
    }
}

/// 12-week GitHub-style grid in palette colors. Columns are weeks, rows Mon to Sun.
struct HabitHeatmap: View {
    @Environment(HabitStore.self) private var habits
    let habit: Habit

    var body: some View {
        let grid = Streaks.heatmap(today: habits.todayKey, weeks: 12, calendar: habits.calendar)
        let done = habits.checkIns[habit.id] ?? []
        HStack(spacing: 2) {
            ForEach(grid, id: \.first) { week in
                VStack(spacing: 2) {
                    ForEach(week, id: \.self) { day in
                        Rectangle()
                            .fill(color(day: day, done: done))
                            .frame(width: 9, height: 9)
                            .help(day)
                    }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(done.count) check-ins in the last 12 weeks")
    }

    private func color(day: String, done: Set<String>) -> AnyShapeStyle {
        if day > habits.todayKey { return AnyShapeStyle(.clear) }
        if done.contains(day) { return AnyShapeStyle(.tint) }
        return AnyShapeStyle(.quaternary)
    }
}

struct HabitEditor: View {
    @Environment(HabitStore.self) private var habits
    @Environment(NotificationService.self) private var notifications
    let habit: Habit?
    let done: () -> Void

    @State private var name = ""
    @State private var icon = "⭐️"
    @State private var weekly = false
    @State private var timesPerWeek = 3
    @State private var reminder = false
    @State private var reminderTime = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date()) ?? Date()

    private let iconChoices = ["⭐️", "💪", "🏃", "📚", "💧", "🧘", "🥗", "😴", "✍️", "🎸", "🧹", "💊"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PixelText(text: habit == nil ? "new habit" : "edit habit", scale: 2)
                Spacer()
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            TextField("e.g. hit the gym", text: $name).textFieldStyle(.roundedBorder)
            Text("the robot will ask \"did you \(name.isEmpty ? "hit the gym" : name) today?\"")
                .font(.caption).foregroundStyle(.secondary)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30)), count: 8), spacing: 4) {
                ForEach(iconChoices, id: \.self) { choice in
                    Text(choice)
                        .font(.title3)
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: 6).fill(icon == choice ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.clear)))
                        .onTapGesture { icon = choice }
                        .accessibilityLabel(choice)
                }
            }

            Picker("How often", selection: $weekly) {
                Text("Every day").tag(false)
                Text("Times per week").tag(true)
            }
            .pickerStyle(.segmented)
            if weekly {
                Stepper("\(timesPerWeek) times a week", value: $timesPerWeek, in: 1...7)
            }

            Toggle("Remind me", isOn: $reminder)
            if reminder {
                DatePicker("At", selection: $reminderTime, displayedComponents: .hourAndMinute)
            }
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial)
        .onAppear(perform: load)
    }

    private func load() {
        guard let habit else { return }
        name = habit.name
        icon = habit.icon
        weekly = habit.timesPerWeek > 0
        timesPerWeek = max(1, habit.timesPerWeek)
        reminder = habit.reminderEnabled
        reminderTime = Calendar.current.date(bySettingHour: habit.reminderMinutes / 60,
                                             minute: habit.reminderMinutes % 60, second: 0, of: Date()) ?? Date()
    }

    private func save() {
        let c = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        let minutes = (c.hour ?? 18) * 60 + (c.minute ?? 0)
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let habit {
            habits.update(habit) {
                $0.name = trimmed
                $0.icon = icon
                $0.timesPerWeek = weekly ? timesPerWeek : 0
                $0.reminderEnabled = reminder
                $0.reminderMinutes = minutes
            }
        } else {
            habits.add(name: trimmed, icon: icon, timesPerWeek: weekly ? timesPerWeek : 0,
                       reminder: reminder ? minutes : nil)
        }
        if reminder { Task { await notifications.requestAuthorization() } }
        done()
    }
}
