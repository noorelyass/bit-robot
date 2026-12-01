import AppKit
import SwiftUI
import RobotKit

/// First-launch tour, told by the robot. Every step can be skipped.
struct OnboardingView: View {
    @Bindable var settings: AppSettings
    @Environment(PaletteProvider.self) private var palettes
    @Environment(NotificationService.self) private var notifications
    @Environment(CalendarService.self) private var calendar
    let openSettings: () -> Void
    let finish: () -> Void

    @State private var step = 0
    @State private var launchAtLogin = true
    private let steps = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                RobotBadge(palette: palettes.palette, size: 44)
                PixelText(text: title, scale: 2.5)
                Spacer()
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack {
                HStack(spacing: 4) {
                    ForEach(0..<steps, id: \.self) { i in
                        Rectangle().fill(i <= step ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary)).frame(width: 14, height: 4)
                    }
                }
                Spacer()
                if step < steps - 1 {
                    Button("Skip setup") { complete() }.buttonStyle(.borderless)
                }
                if step > 0 {
                    Button("Back") { step -= 1 }
                }
                Button(step == steps - 1 ? "Let's go" : "Next") {
                    if step == steps - 1 { complete() } else { step += 1 }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420, height: 440)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(palettes.palette.uiAccent.color.opacity(0.4)))
        .tint(palettes.palette.uiAccent.color)
    }

    private var name: String { settings.displayName.lowercased() }

    private var title: String {
        switch step {
        case 0: return "hi! i'm \(name)"
        case 1: return "pick my colors"
        case 2: return "your day"
        case 3: return "notifications"
        case 4: return "calendar"
        default: return "almost done"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case 0:
            VStack(alignment: .leading, spacing: 10) {
                Text("i live on your screen, hold your to-dos, guard your focus sessions and keep track of your habits. i'll tease you a little. it's out of love.")
                TextField("My name", text: $settings.robotName)
                    .textFieldStyle(.roundedBorder)
                Text("you can call me something else. i'll answer to it.").font(.caption).foregroundStyle(.secondary)
                LabeledContent("Sass level") {
                    Picker("", selection: $settings.sassLevel) {
                        Text("sweet").tag(0)
                        Text("lightly sassy").tag(1)
                        Text("extra").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
        case 1:
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ForEach(PaletteID.allCases) { id in
                        VStack(spacing: 4) {
                            PaletteSwatch(id: id, selected: settings.paletteID == id,
                                          palette: id == settings.paletteID ? palettes.palette : PaletteProvider.resolve(id))
                                .onTapGesture { settings.paletteID = id }
                            Text(id.displayName).font(.caption2).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center).frame(width: 70)
                        }
                    }
                }
                Picker("Size", selection: $settings.robotSize) {
                    ForEach(RobotSize.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        case 2:
            VStack(alignment: .leading, spacing: 10) {
                Text("late nights count as the same day until the reset. during quiet hours i get sleepy and stay quiet.")
                DatePicker("New day starts at", selection: timeBinding(\.dayResetMinutes), displayedComponents: .hourAndMinute)
                DatePicker("Quiet hours from", selection: timeBinding(\.quietStartMinutes), displayedComponents: .hourAndMinute)
                DatePicker("to", selection: timeBinding(\.quietEndMinutes), displayedComponents: .hourAndMinute)
            }
        case 3:
            VStack(alignment: .leading, spacing: 10) {
                Text("i mostly talk in speech bubbles. notifications are only for the important stuff: focus sessions ending, events coming up, urgent tasks, habit reminders and your daily recap.")
                if notifications.authorized {
                    Label("notifications are on", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Button("Allow notifications") { Task { await notifications.requestAuthorization() } }
                        .buttonStyle(.borderedProminent)
                }
            }
        case 4:
            VStack(alignment: .leading, spacing: 10) {
                Text("connect your calendar so i can tell you what's next and stay quiet during meetings. i only read it, never change it. google calendars added to macOS Calendar work too.")
                switch calendar.access {
                case .granted:
                    Label("calendar connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .notDetermined:
                    Button("Connect Calendar") { Task { await calendar.requestAccess() } }.buttonStyle(.borderedProminent)
                case .denied:
                    Button("Open Privacy Settings") { calendar.openPrivacySettings() }
                }
            }
        default:
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Start \(name) when I log in", isOn: $launchAtLogin)
                Text("optional extras, any time in Settings → Integrations:").font(.callout)
                Label("Notion: two-way task sync with a database", systemImage: "n.square")
                Label("Claude: chat, plan my day, smarter quick add, recaps", systemImage: "sparkles")
                Button("Open Settings") { openSettings() }.buttonStyle(.link)
                Divider()
                Text("click me to open your list, or press ⌃⌥Space from anywhere to add a task.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func complete() {
        if launchAtLogin && !LaunchAtLogin.isEnabled { LaunchAtLogin.set(true) }
        finish()
    }

    private func timeBinding(_ keyPath: ReferenceWritableKeyPath<AppSettings, Int>) -> Binding<Date> {
        Binding(
            get: {
                let m = settings[keyPath: keyPath]
                return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                settings[keyPath: keyPath] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        )
    }
}

/// Shows the onboarding in its own floating window, near the robot.
@MainActor
final class OnboardingController: NSObject, NSWindowDelegate {
    static let doneKey = "onboarding.done.v1"
    private var panel: KeyablePanel?
    private let makeView: (@escaping () -> Void) -> AnyView
    var anchorProvider: (() -> (rect: NSRect, screen: NSScreen)?)?

    init(makeView: @escaping (@escaping () -> Void) -> AnyView) {
        self.makeView = makeView
    }

    static var isDone: Bool { UserDefaults.standard.bool(forKey: doneKey) }

    func show() {
        let panel = KeyablePanel(size: NSSize(width: 420, height: 440))
        panel.onCancel = { [weak self] in self?.finish() }
        let host = NSHostingView(rootView: makeView { [weak self] in self?.finish() })
        host.frame = NSRect(x: 0, y: 0, width: 420, height: 440)
        panel.contentView = host
        if let anchor = anchorProvider?() {
            let area = anchor.screen.visibleFrame.insetBy(dx: 12, dy: 12)
            var x = anchor.rect.midX > area.midX ? anchor.rect.minX - 440 : anchor.rect.maxX + 20
            x = min(max(x, area.minX), area.maxX - 420)
            let y = min(max(anchor.rect.minY, area.minY), area.maxY - 440)
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        } else {
            panel.center()
        }
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func finish() {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        panel?.orderOut(nil)
        panel = nil
    }
}
