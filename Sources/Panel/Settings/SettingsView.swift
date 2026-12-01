import SwiftUI
import RobotKit
import KeyboardShortcuts

struct SettingsView: View {
    @Bindable var settings: AppSettings
    var palettes: PaletteProvider
    var notifications: NotificationService
    var calendar: CalendarService
    var sync: NotionSyncEngine
    var ai: AIService
    var exportJSON: () -> Void = {}
    var exportCSV: () -> Void = {}

    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var needsApproval = LaunchAtLogin.needsApproval

    var body: some View {
        Form {
            Section("Robot") {
                TextField("Name", text: $settings.robotName, prompt: Text(AppSettings.defaultRobotName))

                Picker("Size", selection: $settings.robotSize) {
                    ForEach(RobotSize.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)

                LabeledContent("Palette") {
                    HStack(spacing: 10) {
                        ForEach(PaletteID.allCases) { id in
                            PaletteSwatch(id: id, selected: settings.paletteID == id,
                                          // The live palette for the selected one, so the
                                          // adaptive swatch follows dark mode / accent color.
                                          palette: id == settings.paletteID ? palettes.palette : PaletteProvider.resolve(id))
                                .onTapGesture { settings.paletteID = id }
                        }
                    }
                }
                Text(settings.paletteID.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Wander around when idle", isOn: $settings.wanderingEnabled)
                Picker("Walking speed", selection: $settings.wanderSpeed) {
                    ForEach(WanderSpeed.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(!settings.wanderingEnabled)
            }

            Section("Personality") {
                LabeledContent("Sass level") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Slider(value: Binding(
                            get: { Double(settings.sassLevel) },
                            set: { settings.sassLevel = Int($0.rounded()) }
                        ), in: 0...2, step: 1)
                        .frame(width: 200)
                        Text(sassDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Day") {
                DatePicker("New day starts at", selection: timeBinding(\.dayResetMinutes),
                           displayedComponents: .hourAndMinute)
                DatePicker("Quiet hours from", selection: timeBinding(\.quietStartMinutes),
                           displayedComponents: .hourAndMinute)
                DatePicker("to", selection: timeBinding(\.quietEndMinutes),
                           displayedComponents: .hourAndMinute)
                DatePicker("Daily recap at", selection: timeBinding(\.recapMinutes),
                           displayedComponents: .hourAndMinute)
                Picker("Weekly recap on", selection: $settings.weeklyRecapWeekday) {
                    ForEach(1...7, id: \.self) { d in
                        Text(Calendar.current.weekdaySymbols[d - 1]).tag(d)
                    }
                }
                Text("Late nights count as the same day until the reset time. During quiet hours \(settings.displayName) gets sleepy and only talks when you poke it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Focus") {
                Stepper("Focus: \(settings.focusMinutes) min", value: $settings.focusMinutes, in: 5...120, step: 5)
                Stepper("Short break: \(settings.shortBreakMinutes) min", value: $settings.shortBreakMinutes, in: 1...30)
                Stepper("Long break: \(settings.longBreakMinutes) min", value: $settings.longBreakMinutes, in: 5...60, step: 5)
                Stepper("Long break every \(settings.roundsBeforeLongBreak) rounds", value: $settings.roundsBeforeLongBreak, in: 2...8)
                Toggle("Start breaks automatically", isOn: $settings.autoStartBreaks)
                Toggle("Chiptune sounds", isOn: $settings.soundsEnabled)
            }

            Section("Calendar") {
                switch calendar.access {
                case .granted:
                    ForEach(calendar.calendars) { cal in
                        Toggle(isOn: Binding(
                            get: { !settings.excludedCalendarIDs.contains(cal.id) },
                            set: { on in
                                if on { settings.excludedCalendarIDs.remove(cal.id) } else { settings.excludedCalendarIDs.insert(cal.id) }
                                calendar.refresh()
                            }
                        )) {
                            HStack(spacing: 6) {
                                Circle().fill(cal.color).frame(width: 8, height: 8)
                                Text(cal.title)
                                Text(cal.source).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Stepper("Heads-up \(settings.eventLeadMinutes) min before events", value: $settings.eventLeadMinutes, in: 1...60)
                    Toggle("Go see-through during events", isOn: $settings.dimDuringEvents)
                case .notDetermined:
                    HStack {
                        Text("Show what's next and stay quiet during meetings. Read-only.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Connect Calendar") { Task { await calendar.requestAccess() } }
                    }
                case .denied:
                    HStack {
                        Text("Calendar access is off.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Privacy Settings") { calendar.openPrivacySettings() }
                    }
                }
            }

            NotionSettingsSection(sync: sync)

            ClaudeSettingsSection(settings: settings, ai: ai)

            Section("Notifications") {
                ForEach(NotificationKind.allCases) { kind in
                    Toggle(kind.label, isOn: Binding(
                        get: { settings.notificationsEnabled(kind) },
                        set: { settings.notificationToggles[kind] = $0 }
                    ))
                }
                HStack {
                    Text(notifications.authorized ? "Notifications are allowed." : "Notifications aren't allowed yet.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if !notifications.authorized {
                        Button("Allow") { Task { await notifications.requestAuthorization() } }
                            .controlSize(.small)
                    }
                }
                Text("Quiet hours and macOS Focus / Do Not Disturb silence these too.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Shortcuts") {
                KeyboardShortcuts.Recorder("Quick add", name: .quickAdd)
                KeyboardShortcuts.Recorder("Open panel", name: .togglePanel)
                KeyboardShortcuts.Recorder("Start focus", name: .startFocus)
            }

            Section("General") {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in
                        LaunchAtLogin.set(newValue)
                        launchAtLogin = LaunchAtLogin.isEnabled
                        needsApproval = LaunchAtLogin.needsApproval
                    }
                ))
                HStack {
                    Text("Export data")
                    Spacer()
                    Button("JSON (everything)…", action: exportJSON)
                    Button("Tasks CSV…", action: exportCSV)
                }
                if needsApproval {
                    HStack {
                        Text("macOS needs you to allow this in Login Items.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Open Login Items") { LaunchAtLogin.openLoginItemsSettings() }
                            .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 640)
        .tint(palettes.palette.uiAccent.color)
    }

    private var sassDescription: String {
        switch settings.sassLevel {
        case 0: return "sweet"
        case 1: return "lightly sassy"
        default: return "extra"
        }
    }

    /// Bridges "minutes after midnight" settings to a time-only DatePicker.
    private func timeBinding(_ keyPath: ReferenceWritableKeyPath<AppSettings, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minutes = settings[keyPath: keyPath]
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60,
                                             second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                settings[keyPath: keyPath] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        )
    }
}

private struct PaletteSwatch: View {
    let id: PaletteID
    let selected: Bool
    let palette: Palette

    var body: some View {
        Image(nsImage: SpriteRenderer.previewImage(palette: palette))
            .interpolation(.none) // crisp pixels
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 48, height: 48)
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(selected ? 0.18 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selected ? palette.uiAccent.color : .clear, lineWidth: 2)
            )
            .help(id.displayName)
            .accessibilityLabel(id.displayName)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .contentShape(Rectangle())
    }
}
