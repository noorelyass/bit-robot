import Foundation
import Network
import Observation
import RobotKit

/// Two-way task sync with one Notion database.
///
/// - Pull every 5 minutes and when the panel opens; push local changes shortly
///   after they happen (debounced).
/// - Offline: local changes stay flagged (`needsPush`, saved in the database) and
///   go out when the connection returns.
/// - Conflicts: last-edited wins (Notion `last_edited_time` vs local `updatedAt`),
///   and every conflict is logged for Settings → Notion.
@MainActor
@Observable
final class NotionSyncEngine {
    enum Status: Equatable {
        case off
        case idle(Date?)
        case syncing
        case offline
        case error(String)
    }

    enum Mode: String, CaseIterable, Identifiable {
        case everything
        case taggedOnly
        var id: String { rawValue }
        var label: String { self == .everything ? "Sync every task" : "Only tasks tagged #notion" }
    }

    struct Conflict: Codable, Identifiable {
        var id = UUID()
        let date: Date
        let title: String
        let winner: String
    }

    private(set) var status: Status = .off
    private(set) var conflicts: [Conflict] = []
    private(set) var databases: [(id: String, title: String)] = []
    private(set) var schema: [NotionProperty] = []

    // Persisted configuration (not secret).
    var enabled: Bool { didSet { save(); enabled ? syncSoon() : (status = .off) } }
    var databaseID: String? { didSet { save() } }
    var databaseTitle: String? { didSet { save() } }
    var mapping: NotionMapping? { didSet { save() } }
    var mode: Mode { didSet { save() } }
    var hasToken: Bool { KeychainService.has(.notionToken) }

    @ObservationIgnored private let store: TaskStore
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var lastPull: Date?
    @ObservationIgnored private var pushWork: DispatchWorkItem?
    @ObservationIgnored private var pullTimer: Timer?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var rerun = false
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var online = true

    private enum Keys {
        static let config = "notion.config.v1"
        static let conflicts = "notion.conflicts.v1"
    }

    private struct Config: Codable {
        var enabled = false
        var databaseID: String?
        var databaseTitle: String?
        var mapping: NotionMapping?
        var mode = Mode.everything.rawValue
        var lastPull: Date?
    }

    init(store: TaskStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
        let config = UserDefaults.standard.data(forKey: Keys.config)
            .flatMap { try? JSONDecoder().decode(Config.self, from: $0) } ?? Config()
        enabled = config.enabled
        databaseID = config.databaseID
        databaseTitle = config.databaseTitle
        mapping = config.mapping
        mode = Mode(rawValue: config.mode) ?? .everything
        lastPull = config.lastPull
        conflicts = UserDefaults.standard.data(forKey: Keys.conflicts)
            .flatMap { try? JSONDecoder().decode([Conflict].self, from: $0) } ?? []
        status = enabled ? .idle(lastPull) : .off

        store.onEvent { [weak self] event in
            switch event {
            case .rolledOver: break
            default: self?.schedulePush()
            }
        }

        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let cameBack = up && !self.online
                self.online = up
                if !up, self.enabled { self.status = .offline }
                if cameBack { self.syncSoon() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "notion.network"))

        let t = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncSoon() }
        }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        pullTimer = t
        if enabled { syncSoon() }
    }

    private func save() {
        let config = Config(enabled: enabled, databaseID: databaseID, databaseTitle: databaseTitle,
                            mapping: mapping, mode: mode.rawValue, lastPull: lastPull)
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Keys.config)
        }
    }

    var isConfigured: Bool { hasToken && databaseID != nil && mapping != nil }

    private func client() -> NotionClient? {
        KeychainService.read(.notionToken).map { NotionClient(token: $0) }
    }

    // MARK: Setup (Settings)

    func saveToken(_ token: String) {
        KeychainService.save(token, for: .notionToken)
        databases = []
        Task { await loadDatabases() }
    }

    func removeToken() {
        KeychainService.delete(.notionToken)
        enabled = false
        databases = []
        schema = []
    }

    func loadDatabases() async {
        guard let client = client() else { return }
        do {
            databases = try await client.searchDatabases()
            if case .error = status { status = enabled ? .idle(lastPull) : .off }
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    /// Picks a database and auto-detects the property mapping.
    func selectDatabase(id: String, title: String) async {
        guard let client = client() else { return }
        do {
            let db = try await client.database(id)
            schema = NotionProperty.schema(fromDatabase: db)
            if databaseID != id || mapping == nil {
                mapping = NotionMapping.autoDetect(schema)
                lastPull = nil // full pull for a new database
            }
            databaseID = id
            databaseTitle = title
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    func loadSchema() async {
        guard let client = client(), let id = databaseID else { return }
        if let db = try? await client.database(id) {
            schema = NotionProperty.schema(fromDatabase: db)
        }
    }

    /// Turning sync on: only open tasks (and today's completed ones) go up at first,
    /// not your whole history.
    func enable() {
        let today = store.todayKey
        store.applyRemoteChanges {
            for task in store.allTasks(includeDeleted: true) where task.notionPageID == nil {
                let recent = task.completedAt.map { store.clock.dayKey(for: $0) == today } ?? true
                if task.deletedAt != nil || !recent { task.needsPush = false }
            }
        }
        enabled = true
    }

    // MARK: Sync loop

    /// Push soon after a local change (debounced so typing doesn't spam the API).
    func schedulePush() {
        guard enabled else { return }
        pushWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.syncSoon(pull: false) }
        }
        pushWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    func syncSoon(pull: Bool = true) {
        guard enabled, isConfigured else { return }
        if running {
            rerun = true
            return
        }
        Task { await sync(pull: pull) }
    }

    private func sync(pull: Bool) async {
        guard let client = client(), let dbID = databaseID, let mapping else { return }
        guard online else {
            status = .offline
            return
        }
        running = true
        status = .syncing
        defer {
            running = false
            if rerun {
                rerun = false
                syncSoon()
            }
        }
        do {
            try await push(client: client, database: dbID, mapping: mapping)
            if pull { try await self.pull(client: client, database: dbID, mapping: mapping) }
            status = .idle(lastPull ?? Date())
            Log.sync.info("notion sync ok")
        } catch {
            status = online ? .error(error.localizedDescription) : .offline
            Log.sync.error("notion sync failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func shouldSync(_ task: TodoTask) -> Bool {
        task.notionPageID != nil || mode == .everything || task.tags.contains { $0.lowercased() == "notion" }
    }

    private func push(client: NotionClient, database: String, mapping: NotionMapping) async throws {
        let cal = settings.dayClock.calendar
        let pending = store.allTasks(includeDeleted: true).filter { $0.needsPush && shouldSync($0) }
        for task in pending {
            if task.deletedAt != nil {
                if let page = task.notionPageID {
                    _ = try await client.updatePage(page, properties: nil, archived: true)
                }
                store.applyRemoteChanges { task.needsPush = false }
                continue
            }
            let props = mapping.encode(snapshot(task), calendar: cal)
            if let page = task.notionPageID {
                _ = try await client.updatePage(page, properties: props)
                store.applyRemoteChanges { task.needsPush = false }
            } else {
                let created = try await client.createPage(database: database, properties: props)
                store.applyRemoteChanges {
                    task.notionPageID = created["id"]?.string
                    task.needsPush = false
                }
            }
        }
    }

    private func pull(client: NotionClient, database: String, mapping: NotionMapping) async throws {
        let started = Date()
        // Overlap a little: Notion timestamps are rounded to the minute.
        let since = lastPull.map { $0.addingTimeInterval(-120) }
        let pages = try await client.queryPages(database: database, editedSince: since)
        let cal = settings.dayClock.calendar
        let byPage = Dictionary(store.allTasks(includeDeleted: true).compactMap { t in t.notionPageID.map { ($0, t) } },
                                uniquingKeysWith: { a, _ in a })

        store.applyRemoteChanges {
            for page in pages {
                guard let remote = mapping.decode(page: page, calendar: cal) else { continue }
                if let local = byPage[remote.pageID] {
                    if remote.archived {
                        if local.deletedAt == nil { local.deletedAt = Date() }
                        continue
                    }
                    if snapshot(local) == snapshot(of: remote) { continue }
                    if local.needsPush {
                        // Both sides changed: last edit wins.
                        let decision = ConflictResolver.resolve(localUpdatedAt: local.updatedAt, remoteEditedAt: remote.lastEdited)
                        logConflict(title: local.title, winner: decision == .takeRemote ? "Notion" : "this Mac")
                        if decision == .keepLocal { continue }
                    }
                    apply(remote, to: local)
                } else if !remote.archived {
                    let task = TodoTask(title: remote.title)
                    task.source = .notion
                    task.notionPageID = remote.pageID
                    apply(remote, to: task)
                    task.createdAt = Date()
                    task.sortOrder = Double(Date().timeIntervalSince1970) // after existing ones
                    store.context.insert(task)
                }
            }
        }
        lastPull = started
        save()
    }

    private func apply(_ remote: RemoteTask, to task: TodoTask) {
        task.title = remote.title
        task.priority = remote.priority
        task.due = remote.due
        task.hasDueTime = remote.hasTime
        task.tags = remote.tags
        if let due = remote.due {
            task.day = TaskTiming.dayKey(due: due, hasTime: remote.hasTime, clock: settings.dayClock)
        }
        if remote.isDone && task.completedAt == nil { task.completedAt = remote.lastEdited }
        if !remote.isDone { task.completedAt = nil }
        task.updatedAt = remote.lastEdited
        task.needsPush = false
    }

    private func snapshot(_ t: TodoTask) -> LocalTaskSnapshot {
        LocalTaskSnapshot(title: t.title, isDone: t.isCompleted, priority: t.priority, due: t.due,
                          hasTime: t.hasDueTime, tags: t.tags)
    }

    private func snapshot(of r: RemoteTask) -> LocalTaskSnapshot {
        LocalTaskSnapshot(title: r.title, isDone: r.isDone, priority: r.priority, due: r.due, hasTime: r.hasTime, tags: r.tags)
    }

    private func logConflict(title: String, winner: String) {
        conflicts.insert(Conflict(date: Date(), title: title, winner: winner), at: 0)
        conflicts = Array(conflicts.prefix(50))
        if let data = try? JSONEncoder().encode(conflicts) {
            UserDefaults.standard.set(data, forKey: Keys.conflicts)
        }
        Log.sync.info("conflict resolved, winner: \(winner, privacy: .public)")
    }

    func clearConflicts() {
        conflicts = []
        UserDefaults.standard.removeObject(forKey: Keys.conflicts)
    }
}
