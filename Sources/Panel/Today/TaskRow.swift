import SwiftUI
import RobotKit

struct TaskRow: View {
    @Environment(TaskStore.self) private var store
    let task: TodoTask
    var onEdit: (TodoTask) -> Void
    var onPickSnoozeDate: (TodoTask) -> Void

    @State private var hovering = false

    var body: some View {
        let overdue = task.isOverdue(clock: store.clock)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { store.toggleComplete(task) }
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(task.isCompleted ? AnyShapeStyle(.tint) : AnyShapeStyle(task.priority.color))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.isCompleted ? "Mark not done" : "Mark done")

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                    .lineLimit(2)
                meta(overdue: overdue)
            }

            Spacer(minLength: 0)

            if hovering && !task.isCompleted {
                Menu {
                    snoozeItems
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Snooze")
                .accessibilityLabel("Snooze")
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { onEdit(task) }
        .contextMenu {
            Button("Edit…") { onEdit(task) }
            Button(task.isCompleted ? "Mark Not Done" : "Mark Done") { store.toggleComplete(task) }
            if !task.isCompleted {
                Menu("Snooze") { snoozeItems }
            }
            Menu("Priority") {
                ForEach([TaskPriority.high, .medium, .low, .none]) { p in
                    Button(p.label) { store.update(task) { $0.priority = p } }
                }
            }
            Divider()
            Button("Delete", role: .destructive) { store.delete(task) }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var snoozeItems: some View {
        Button("Later Today") { store.snooze(task, .laterToday) }
        Button("Tomorrow") { store.snooze(task, .tomorrow) }
        Button("Pick a Date…") { onPickSnoozeDate(task) }
    }

    @ViewBuilder
    private func meta(overdue: Bool) -> some View {
        let hasMeta = task.due != nil || !task.tags.isEmpty || task.rolloverCount > 0 || task.source == .notion
        if hasMeta {
            HStack(spacing: 4) {
                if let due = task.due {
                    Chip(text: (overdue ? "overdue · " : "") + DueFormatter.label(due: due, hasTime: task.hasDueTime, clock: store.clock),
                         systemImage: task.hasDueTime ? "clock" : "calendar",
                         color: overdue ? .red : .secondary)
                }
                if task.rolloverCount > 0 {
                    Chip(text: "rolled over (\(task.rolloverCount))", systemImage: "arrow.uturn.right", color: .orange)
                }
                ForEach(task.tags, id: \.self) { tag in
                    Text("#\(tag)").font(.caption2).foregroundStyle(.secondary)
                }
                if task.source == .notion {
                    Image(systemName: "n.square").font(.caption2).foregroundStyle(.tertiary)
                        .help("Synced with Notion")
                }
            }
        }
    }
}
