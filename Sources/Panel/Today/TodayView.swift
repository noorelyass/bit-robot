import SwiftUI
import RobotKit

struct TodayView: View {
    @Environment(TaskStore.self) private var store
    @Environment(TodaySummary.self) private var summary

    @State private var selection: UUID?
    @State private var editing: TodoTask?
    @State private var snoozing: TodoTask?
    @State private var showDone = false
    @State private var showLater = false

    var body: some View {
        VStack(spacing: 8) {
            SummaryStrip()
                .padding(.horizontal, 12)
            QuickAddField()
                .padding(.horizontal, 12)
            list
        }
        .padding(.top, 8)
        .overlay(alignment: .bottom) { undoToast }
        .overlay {
            if let editing {
                TaskEditor(task: editing) { self.editing = nil }
                    .transition(.opacity)
            } else if let snoozing {
                SnoozeDatePicker(task: snoozing) { self.snoozing = nil }
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: editing?.id)
        .animation(.easeOut(duration: 0.15), value: snoozing?.id)
    }

    private var list: some View {
        List(selection: $selection) {
            Section {
                if store.todayOpen.isEmpty {
                    Text(store.doneToday.isEmpty ? "nothing on the list yet. suspicious." : "all clear. go enjoy yourself.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                }
                ForEach(store.todayOpen) { task in
                    row(task)
                }
                .onMove { from, to in store.move(in: store.todayOpen, from: from, to: to) }
            } header: {
                PixelSectionHeader(title: "today", trailing: store.todayOpen.isEmpty ? nil : "\(store.todayOpen.count) left")
            }

            if !store.doneToday.isEmpty {
                Section(isExpanded: $showDone) {
                    ForEach(store.doneToday) { row($0) }
                } header: {
                    PixelSectionHeader(title: "done today", trailing: "\(store.doneToday.count)")
                }
            }

            ForEach(store.upcoming) { group in
                Section {
                    ForEach(group.tasks) { row($0) }
                } header: {
                    PixelSectionHeader(title: group.title)
                }
            }

            if !store.later.isEmpty {
                Section(isExpanded: $showLater) {
                    ForEach(store.later) { row($0) }
                } header: {
                    PixelSectionHeader(title: "later", trailing: "\(store.later.count)")
                }
            }

            if !store.someday.isEmpty {
                Section {
                    ForEach(store.someday) { row($0) }
                } header: {
                    PixelSectionHeader(title: "no date")
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .onKeyPress(.space) { act { store.toggleComplete($0) } }
        .onKeyPress(.delete) { act { store.delete($0) } }
        .onKeyPress(.deleteForward) { act { store.delete($0) } }
        .onKeyPress(characters: CharacterSet(charactersIn: "es")) { press in
            act { task in
                if press.characters == "e" { editing = task } else { store.snooze(task, .tomorrow) }
            }
        }
    }

    private func row(_ task: TodoTask) -> some View {
        TaskRow(task: task, onEdit: { editing = $0 }, onPickSnoozeDate: { snoozing = $0 })
            .tag(task.id)
    }

    /// Runs `action` on the selected task (keyboard shortcuts).
    private func act(_ action: (TodoTask) -> Void) -> KeyPress.Result {
        guard editing == nil, let id = selection, let task = store.task(id: id) else { return .ignored }
        action(task)
        return .handled
    }

    @ViewBuilder
    private var undoToast: some View {
        if let deleted = store.pendingUndo {
            HStack(spacing: 8) {
                Text("deleted \"\(deleted.title)\"").lineLimit(1).font(.callout)
                Spacer()
                Button("Undo") { store.undoDelete() }
                    .keyboardShortcut("z", modifiers: .command)
                    .buttonStyle(.borderless)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 10))
            .padding(10)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// Top strip: progress, next event, focus/habit summary.
struct SummaryStrip: View {
    @Environment(TaskStore.self) private var store
    @Environment(TodaySummary.self) private var summary
    @Environment(AIService.self) private var ai
    @Environment(PanelState.self) private var panelState

    var body: some View {
        let done = store.doneToday.count
        let total = done + store.todayOpen.count
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(total == 0 ? "no tasks today" : "\(done) of \(total) done")
                    .font(.callout.weight(.medium))
                Spacer()
                ForEach(summary.badges) { badge in
                    Chip(text: badge.text, systemImage: badge.icon, color: badge.color)
                        .help(badge.help ?? "")
                }
                if ai.isConfigured && !store.todayOpen.isEmpty {
                    Button {
                        ai.planMyDay()
                        panelState.overlay = .planDay
                    } label: {
                        Image(systemName: "sparkles")
                    }
                    .buttonStyle(.borderless)
                    .help("Plan my day")
                    .accessibilityLabel("Plan my day")
                }
            }
            PixelProgressBar(progress: total == 0 ? 0 : Double(done) / Double(total))
            if let next = summary.nextUp {
                HStack(spacing: 5) {
                    Image(systemName: "calendar").foregroundStyle(.secondary)
                    Text(next).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
}

/// Small facts from other features shown on the Today tab (next event, focus
/// minutes, habits). Each feature fills in its part as phases land.
@MainActor
@Observable
final class TodaySummary {
    struct Badge: Identifiable {
        let id: String
        let text: String
        let icon: String
        var color: Color = .secondary
        var help: String?
    }

    var nextUp: String?
    var badges: [Badge] = []
}
