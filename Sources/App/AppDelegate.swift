import AppKit
import SwiftUI
import SwiftData
import KeyboardShortcuts

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // Kept alive for the app's lifetime.
    private var container: ModelContainer?
    private var robot: RobotController?
    private var brain: RobotBrain?
    private var menuBar: MenuBarController?
    private var settingsWindow: SettingsWindowController?
    private var panel: PanelController?
    private var quickAdd: QuickAddController?
    private var store: TaskStore?
    private var sync: NotionSyncEngine?
    private var ai: AIService?
    private var onboarding: OnboardingController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let settings = AppSettings.shared
        let palettes = PaletteProvider(settings: settings)
        let container = Persistence.makeContainer()
        let store = TaskStore(context: container.mainContext, settings: settings)
        let focus = FocusController(context: container.mainContext, settings: settings)
        let habits = HabitStore(context: container.mainContext, settings: settings)
        let notifications = NotificationService(settings: settings)
        let sounds = ChiptunePlayer(settings: settings)
        let summary = TodaySummary()
        let calendar = CalendarService(settings: settings)
        let sync = NotionSyncEngine(store: store, settings: settings)
        let stats = StatsService(context: container.mainContext, tasks: store, habits: habits, settings: settings)
        let ai = AIService(settings: settings, tasks: store, habits: habits, focus: focus,
                           calendar: calendar, stats: stats)

        let settingsWindow = SettingsWindowController(settings: settings, palettes: palettes, notifications: notifications, calendar: calendar, sync: sync)
        let robot = RobotController(settings: settings, palettes: palettes)
        let bubbles = BubbleController(palettes: palettes)
        let brain = RobotBrain(settings: settings, robot: robot, bubbles: bubbles)
        robot.onOpenSettings = { settingsWindow.show() }
        let context = container.mainContext
        settingsWindow.actions = SettingsActions(
            exportJSON: {
                do {
                    let data = try ExportService.jsonData(context: context)
                    ExportService.save(data, suggestedName: "robot-export-\(ExportService.dateStamp()).json", type: .json)
                } catch {
                    Log.app.error("export failed: \(error.localizedDescription, privacy: .public)")
                }
            },
            exportCSV: {
                ExportService.save(ExportService.tasksCSV(context: context),
                                   suggestedName: "robot-tasks-\(ExportService.dateStamp()).csv", type: .commaSeparatedText)
            },
            resetApp: { ResetService.resetEverything(context: context) },
            isRobotVisible: { [weak robot] in !(robot?.isRobotHidden ?? false) },
            setRobotVisible: { [weak robot] visible in robot?.setHidden(!visible) },
            showOnboarding: { [weak self] in self?.onboarding?.show() }
        )

        let anchor: () -> (rect: NSRect, screen: NSScreen)? = { [weak robot] in
            guard let robot, !robot.isRobotHidden, let screen = robot.currentScreen else { return nil }
            return (robot.contentFrame, screen)
        }

        // Shared environment for all SwiftUI views.
        func env<V: View>(_ view: V) -> some View {
            view
                .environment(settings)
                .environment(palettes)
                .environment(store)
                .environment(summary)
                .environment(focus)
                .environment(habits)
                .environment(notifications)
                .environment(stats)
                .environment(calendar)
                .environment(sync)
                .environment(ai)
        }

        // Panel
        let panelState = PanelState()
        var panelRef: PanelController?
        let root = env(PanelRootView(openSettings: { settingsWindow.show() },
                                     close: { panelRef?.close() }))
            .environment(panelState)
        let panel = PanelController(state: panelState, rootView: root)
        panelRef = panel
        panel.anchorProvider = anchor
        panel.onOpenChange = { [weak robot, weak store, weak sync] open in
            robot?.setWanderBlocked(open, reason: "panel")
            if open {
                store?.reload()
                sync?.syncSoon() // pull on panel open
            }
        }

        // Quick-add bar
        let quickAdd = QuickAddController { close in AnyView(env(QuickAddBarView(close: close))) }
        quickAdd.anchorProvider = anchor

        brain.panel = panel
        brain.quickAdd = { quickAdd.show() }
        brain.attach(store: store)
        let badge = FocusBadgeController(palettes: palettes)
        badge.anchorProvider = anchor
        brain.attach(focus: focus, habits: habits, notifications: notifications,
                     sounds: sounds, badge: badge, summary: summary)
        notifications.onOpen = { kind, _ in
            switch kind {
            case .focus: panel.show(tab: .focus)
            case .habit: panel.show(tab: .habits)
            case .recap: panel.show(tab: .stats, overlay: .dailyRecap)
            case .due, .event: panel.show(tab: .today)
            }
        }
        brain.stats = stats
        brain.attach(calendar: calendar)
        brain.onRecapShown = { kind, _ in ai.writeRecap(kind) }
        ai.startFocus = { [weak brain] task, minutes in brain?.startFocus(task: task, minutes: minutes) }
        settingsWindow.ai = ai
        store.rolloverIfNeeded()

        // Global hotkeys
        KeyboardShortcuts.onKeyUp(for: .quickAdd) { [weak quickAdd] in quickAdd?.toggle() }
        KeyboardShortcuts.onKeyUp(for: .togglePanel) { [weak panel] in panel?.toggle() }
        KeyboardShortcuts.onKeyUp(for: .startFocus) { [weak brain] in brain?.toggleFocus() }

        self.sync = sync
        self.ai = ai
        self.container = container
        self.store = store
        self.settingsWindow = settingsWindow
        self.robot = robot
        self.brain = brain
        self.panel = panel
        self.quickAdd = quickAdd
        self.menuBar = MenuBarController(
            robot: robot, brain: brain, settings: settings, focus: focus,
            actions: .init(
                openSettings: { settingsWindow.show() },
                openPanel: { panel.show() },
                quickAdd: { quickAdd.show() }
            )
        )
        // First launch: a short tour from the robot.
        let onboarding = OnboardingController { finish in
            AnyView(env(OnboardingView(settings: settings, openSettings: { settingsWindow.show() }, finish: finish)))
        }
        onboarding.anchorProvider = anchor
        self.onboarding = onboarding
        if !OnboardingController.isDone {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { onboarding.show() }
        }
        Log.app.info("launched")
    }
}
