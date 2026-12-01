import SwiftUI
import Charts
import RobotKit

struct StatsTabView: View {
    @Environment(StatsService.self) private var stats
    @Environment(TaskStore.self) private var store
    @Environment(FocusController.self) private var focus
    @Environment(HabitStore.self) private var habits
    @Environment(PanelState.self) private var panelState
    @State private var range = 0

    var body: some View {
        // Read these so the view refreshes when data changes.
        let _ = (store.doneToday.count, store.todayOpen.count, focus.logRevision, habits.checkIns.count)
        VStack(spacing: 10) {
            Picker("Range", selection: $range) {
                Text("Today").tag(0)
                Text("This week").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if range == 0 { todayView } else { weekView }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .padding(.top, 8)
    }

    // MARK: Today

    private var todayView: some View {
        let s = stats.today()
        return VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                StatCard(title: "tasks done", value: "\(s.tasksCompleted)", detail: "of \(s.tasksPlanned) planned", icon: "checkmark.circle")
                StatCard(title: "focus", value: "\(s.focusMinutes)", detail: "minutes", icon: "headphones")
                StatCard(title: "habits", value: "\(habits.doneTodayCount)", detail: "of \(habits.habits.count) checked", icon: "flame")
                StatCard(title: "best streak", value: "\(habits.habits.map { habits.streak($0).current }.max() ?? 0)",
                         detail: "days", icon: "bolt")
            }

            if !habits.habits.isEmpty {
                PixelSectionHeader(title: "streaks")
                ForEach(habits.habits) { h in
                    let st = habits.streak(h)
                    HStack {
                        Text("\(h.icon) \(h.name)")
                        Spacer()
                        Text("\(st.current) \(st.unit)\(st.current == 1 ? "" : "s")").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.callout)
                }
            }

            Button {
                panelState.overlay = .dailyRecap
            } label: {
                Label("Today's recap", systemImage: "doc.text.magnifyingglass").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    // MARK: Week

    private var weekView: some View {
        let week = stats.week()
        let cal = stats.clock.calendar
        let rolled = stats.mostRolledOver()
        return VStack(alignment: .leading, spacing: 14) {
            chart("tasks completed", week.map { ($0.day, Double($0.tasksCompleted)) }, cal: cal)
            chart("focus minutes", week.map { ($0.day, Double($0.focusMinutes)) }, cal: cal)
            if week.contains(where: { $0.habitsTotal > 0 }) {
                chart("daily habits %", week.map { ($0.day, ($0.habitRate * 100).rounded()) }, cal: cal, maxY: 100)
            }

            PixelSectionHeader(title: "keeps slipping")
            if rolled.isEmpty {
                Text("nothing keeps rolling over. impressive.").font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(Array(rolled.enumerated()), id: \.offset) { _, t in
                    HStack {
                        Text(t.title).lineLimit(1)
                        Spacer()
                        Chip(text: "\(t.rolloverCount)×", systemImage: "arrow.uturn.right", color: .orange)
                    }
                    .font(.callout)
                }
            }

            Button {
                panelState.overlay = .weeklyRecap
            } label: {
                Label("Weekly recap", systemImage: "calendar.badge.checkmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func chart(_ title: String, _ points: [(String, Double)], cal: Calendar, maxY: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            PixelSectionHeader(title: title, trailing: "total \(Int(points.reduce(0) { $0 + $1.1 }))\(maxY == nil ? "" : "")")
            Chart {
                ForEach(points, id: \.0) { day, value in
                    BarMark(x: .value("Day", StatsService.shortDay(day, calendar: cal)),
                            y: .value(title, value))
                        .foregroundStyle(.tint)
                        .cornerRadius(2)
                }
            }
            .chartYScale(domain: 0...(maxY ?? max(1, points.map(\.1).max() ?? 1)))
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
            .frame(height: 90)
            .accessibilityLabel(title)
        }
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let detail: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            PixelText(text: value, scale: 3).foregroundStyle(.tint)
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.4)))
        .accessibilityElement(children: .combine)
    }
}
