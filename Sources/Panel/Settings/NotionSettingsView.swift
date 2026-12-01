import SwiftUI
import RobotKit

/// Settings → Notion: token, database, property mapping, sync mode, status, conflicts.
struct NotionSettingsSection: View {
    @Bindable var sync: NotionSyncEngine
    @State private var tokenInput = ""
    @State private var showConflicts = false

    var body: some View {
        Section("Notion") {
            if !sync.hasToken {
                Text("Create an internal integration at notion.so/my-integrations, share your task database with it, then paste its token here. The token is stored in your Keychain.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    SecureField("Integration token", text: $tokenInput)
                    Button("Save") {
                        sync.saveToken(tokenInput)
                        tokenInput = ""
                    }
                    .disabled(tokenInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } else {
                HStack {
                    Label("Token saved in Keychain", systemImage: "key.fill").font(.callout)
                    Spacer()
                    Button("Remove", role: .destructive) { sync.removeToken() }
                }

                HStack {
                    Picker("Database", selection: Binding(
                        get: { sync.databaseID ?? "" },
                        set: { id in
                            let title = sync.databases.first { $0.id == id }?.title ?? ""
                            Task { await sync.selectDatabase(id: id, title: title) }
                        }
                    )) {
                        if sync.databaseID == nil { Text("Choose…").tag("") }
                        if let id = sync.databaseID, !sync.databases.contains(where: { $0.id == id }) {
                            Text(sync.databaseTitle ?? "Current").tag(id)
                        }
                        ForEach(sync.databases, id: \.id) { db in
                            Text(db.title).tag(db.id)
                        }
                    }
                    Button {
                        Task { await sync.loadDatabases() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Reload databases")
                }

                if sync.mapping != nil {
                    mappingEditor
                    Picker("What to sync", selection: $sync.mode) {
                        ForEach(NotionSyncEngine.Mode.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Two-way sync", isOn: Binding(
                        get: { sync.enabled },
                        set: { $0 ? sync.enable() : (sync.enabled = false) }
                    ))
                    HStack {
                        SyncStatusLabel(status: sync.status)
                        Spacer()
                        Button("Sync Now") { sync.syncSoon() }.disabled(!sync.enabled)
                    }
                    DisclosureGroup("Conflicts (\(sync.conflicts.count))", isExpanded: $showConflicts) {
                        if sync.conflicts.isEmpty {
                            Text("No conflicts. When both sides change, the latest edit wins and it's listed here.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(sync.conflicts) { c in
                            HStack {
                                Text(c.title).lineLimit(1)
                                Spacer()
                                Text("\(c.winner) won · \(c.date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if !sync.conflicts.isEmpty {
                            Button("Clear") { sync.clearConflicts() }
                        }
                    }
                }
            }
        }
        .task {
            if sync.hasToken {
                if sync.databases.isEmpty { await sync.loadDatabases() }
                if sync.schema.isEmpty { await sync.loadSchema() }
            }
        }
    }

    // MARK: Mapping

    @ViewBuilder
    private var mappingEditor: some View {
        let schema = sync.schema
        if schema.isEmpty {
            Text("Loading properties…").font(.caption).foregroundStyle(.secondary)
        } else {
            propertyPicker("Title", types: ["title"], keyPath: \.title, optional: false)
            donePicker(schema)
            propertyPicker("Priority (select)", types: ["select"], keyPath: \.priority)
            if let p = sync.mapping?.priority, let prop = schema.first(where: { $0.name == p }) {
                ForEach(["high", "medium", "low"], id: \.self) { level in
                    Picker("  \(level.capitalized) =", selection: Binding(
                        get: { sync.mapping?.priorityOptions[level] ?? "" },
                        set: { sync.mapping?.priorityOptions[level] = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("—").tag("")
                        ForEach(prop.options, id: \.self) { Text($0).tag($0) }
                    }
                }
            }
            propertyPicker("Due (date)", types: ["date"], keyPath: \.due)
            propertyPicker("Tags (multi-select)", types: ["multi_select"], keyPath: \.tags)
        }
    }

    private func propertyPicker(_ label: String, types: Set<String>,
                                keyPath: WritableKeyPath<NotionMapping, String?>, optional: Bool = true) -> some View {
        Picker(label, selection: Binding(
            get: { sync.mapping?[keyPath: keyPath] ?? "" },
            set: { sync.mapping?[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        )) {
            if optional { Text("Don't sync").tag("") }
            ForEach(sync.schema.filter { types.contains($0.type) }) { Text($0.name).tag($0.name) }
        }
    }

    private func propertyPicker(_ label: String, types: Set<String>,
                                keyPath: WritableKeyPath<NotionMapping, String>, optional: Bool) -> some View {
        Picker(label, selection: Binding(
            get: { sync.mapping?[keyPath: keyPath] ?? "" },
            set: { if !$0.isEmpty { sync.mapping?[keyPath: keyPath] = $0 } }
        )) {
            ForEach(sync.schema.filter { types.contains($0.type) }) { Text($0.name).tag($0.name) }
        }
    }

    @ViewBuilder
    private func donePicker(_ schema: [NotionProperty]) -> some View {
        Picker("Done (checkbox or status)", selection: Binding(
            get: { sync.mapping?.done ?? "" },
            set: { name in
                guard var m = sync.mapping else { return }
                m.done = name.isEmpty ? nil : name
                if let prop = schema.first(where: { $0.name == name }) {
                    m.doneKind = prop.type == "status" ? .status : .checkbox
                    if prop.type == "status" {
                        let guess = NotionMapping.autoDetect([schema.first { $0.type == "title" }!, prop])
                        m.doneValue = guess?.doneValue
                        m.notDoneValue = guess?.notDoneValue
                    }
                }
                sync.mapping = m
            }
        )) {
            Text("Don't sync").tag("")
            ForEach(schema.filter { $0.type == "checkbox" || $0.type == "status" }) { Text($0.name).tag($0.name) }
        }
        if sync.mapping?.doneKind == .status, let name = sync.mapping?.done,
           let prop = schema.first(where: { $0.name == name }) {
            Picker("  Done value", selection: Binding(
                get: { sync.mapping?.doneValue ?? "" },
                set: { sync.mapping?.doneValue = $0 }
            )) {
                ForEach(prop.options, id: \.self) { Text($0).tag($0) }
            }
            Picker("  Not done value", selection: Binding(
                get: { sync.mapping?.notDoneValue ?? "" },
                set: { sync.mapping?.notDoneValue = $0 }
            )) {
                ForEach(prop.options, id: \.self) { Text($0).tag($0) }
            }
        }
    }
}

struct SyncStatusLabel: View {
    let status: NotionSyncEngine.Status

    var body: some View {
        switch status {
        case .off:
            Label("Sync off", systemImage: "icloud.slash").foregroundStyle(.secondary)
        case .idle(let date):
            Label(date.map { "Synced \($0.formatted(.relative(presentation: .named)))" } ?? "Synced",
                  systemImage: "checkmark.icloud").foregroundStyle(.green)
        case .syncing:
            Label("Syncing…", systemImage: "arrow.triangle.2.circlepath.icloud").foregroundStyle(.secondary)
        case .offline:
            Label("Offline. Changes will sync later", systemImage: "icloud.slash").foregroundStyle(.orange)
        case .error(let message):
            Label(message, systemImage: "exclamationmark.icloud").foregroundStyle(.red).lineLimit(2)
        }
    }
}

/// Small icon in the panel header.
struct SyncStatusView: View {
    @Environment(NotionSyncEngine.self) private var sync

    var body: some View {
        if sync.enabled {
            Group {
                switch sync.status {
                case .off: EmptyView()
                case .idle: Image(systemName: "checkmark.icloud").foregroundStyle(.secondary)
                case .syncing: Image(systemName: "arrow.triangle.2.circlepath.icloud").foregroundStyle(.tint)
                case .offline: Image(systemName: "icloud.slash").foregroundStyle(.orange)
                case .error: Image(systemName: "exclamationmark.icloud").foregroundStyle(.red)
                }
            }
            .help(helpText)
            .accessibilityLabel(helpText)
        }
    }

    private var helpText: String {
        switch sync.status {
        case .off: return "Notion sync off"
        case .idle(let d): return d.map { "Notion: synced \($0.formatted(date: .omitted, time: .shortened))" } ?? "Notion: synced"
        case .syncing: return "Notion: syncing"
        case .offline: return "Notion: offline, will sync later"
        case .error(let m): return "Notion: \(m)"
        }
    }
}
