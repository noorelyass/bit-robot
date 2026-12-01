import SwiftUI
import RobotKit

struct FocusTabView: View {
    @Environment(FocusController.self) private var focus
    @Environment(TaskStore.self) private var store
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 12) {
            timerCard
            log
        }
        .padding(12)
    }

    // MARK: Timer

    private var timerCard: some View {
        VStack(spacing: 10) {
            HStack {
                PixelText(text: focus.isActive ? focus.kind.label : "ready", scale: 1.5)
                    .foregroundStyle(.secondary)
                Spacer()
                roundDots
            }

            PixelText(text: FocusController.format(focus.isActive ? focus.remaining : TimeInterval(settings.focusMinutes * 60)),
                      scale: 6)
                .foregroundStyle(focus.status == .paused ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                .accessibilityLabel("Time remaining")

            PixelProgressBar(progress: focus.progress, segments: 30)

            taskPicker

            controls
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.4)))
    }

    private var roundDots: some View {
        let total = max(1, settings.roundsBeforeLongBreak)
        let done = focus.roundsCompleted % total == 0 && focus.roundsCompleted > 0 && focus.kind == .longBreak
            ? total : focus.roundsCompleted % total
        return HStack(spacing: 3) {
            ForEach(0..<total, id: \.self) { i in
                Rectangle()
                    .fill(i < done ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .frame(width: 7, height: 7)
            }
        }
        .help("Rounds until a long break")
    }

    private var taskPicker: some View {
        Menu {
            Button("No task") { focus.link(nil) }
            if !store.todayOpen.isEmpty { Divider() }
            ForEach(store.todayOpen) { task in
                Button(task.title) { focus.link(task) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "link")
                Text(focus.linkedTaskTitle ?? "link a task (optional)")
                    .lineLimit(1)
            }
            .font(.callout)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    @ViewBuilder
    private var controls: some View {
        HStack(spacing: 8) {
            switch focus.status {
            case .idle:
                Button {
                    focus.startFocus(task: focus.linkedTaskID.flatMap { store.task(id: $0) })
                } label: {
                    Label("Start focus", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                Button("Break") { focus.startBreak() }
            case .running:
                Button { focus.pause() } label: { Label("Pause", systemImage: "pause.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                Button("Skip") { focus.skip() }
                Button("End", role: .destructive) { focus.stop() }
            case .paused:
                Button { focus.resume() } label: { Label("Resume", systemImage: "play.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                Button("Skip") { focus.skip() }
                Button("End", role: .destructive) { focus.stop() }
            }
        }
        .controlSize(.large)
    }

    // MARK: Log

    private var log: some View {
        let _ = focus.logRevision
        let sessions = focus.sessions(onDay: store.todayKey)
        let focusMinutes = Int(sessions.filter { $0.kind == .focus }.reduce(0) { $0 + $1.actualSeconds } / 60)
        return VStack(alignment: .leading, spacing: 6) {
            PixelSectionHeader(title: "today's sessions", trailing: "\(focusMinutes) min focused")
            if sessions.isEmpty {
                Text("no sessions yet. the couch is winning.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
            } else {
                List(sessions) { s in
                    HStack(spacing: 8) {
                        Image(systemName: s.kind == .focus ? "headphones" : "cup.and.saucer")
                            .foregroundStyle(s.kind == .focus ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.taskTitle ?? s.kind.label).lineLimit(1)
                            Text("\(s.start.formatted(date: .omitted, time: .shortened)) · \(s.actualMinutes)/\(s.plannedMinutes) min")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: s.completed ? "checkmark.circle" : "xmark.circle")
                            .foregroundStyle(s.completed ? Color.green : Color.secondary)
                            .help(s.completed ? "Completed" : "Ended early")
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
