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

    func applicationDidFinishLaunching(_ notification: Notification) {
        let settings = AppSettings.shared
        let palettes = PaletteProvider(settings: settings)
        let container = Persistence.makeContainer()
        let store = TaskStore(context: container.mainContext, settings: settings)
        let summary = TodaySummary()

        let settingsWindow = SettingsWindowController(settings: settings, palettes: palettes)
        let robot = RobotController(settings: settings, palettes: palettes)
        let bubbles = BubbleController(palettes: palettes)
        let brain = RobotBrain(settings: settings, robot: robot, bubbles: bubbles)
        robot.onOpenSettings = { settingsWindow.show() }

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
        panel.onOpenChange = { [weak robot, weak store] open in
            robot?.wanderSuppressed = open
            if open { store?.reload() }
        }

        // Quick-add bar
        let quickAdd = QuickAddController { close in AnyView(env(QuickAddBarView(close: close))) }
        quickAdd.anchorProvider = anchor

        brain.panel = panel
        brain.quickAdd = { quickAdd.show() }
        brain.attach(store: store)
        store.rolloverIfNeeded()

        // Global hotkeys
        KeyboardShortcuts.onKeyUp(for: .quickAdd) { [weak quickAdd] in quickAdd?.toggle() }
        KeyboardShortcuts.onKeyUp(for: .togglePanel) { [weak panel] in panel?.toggle() }

        self.container = container
        self.store = store
        self.settingsWindow = settingsWindow
        self.robot = robot
        self.brain = brain
        self.panel = panel
        self.quickAdd = quickAdd
        self.menuBar = MenuBarController(
            robot: robot, brain: brain, settings: settings,
            actions: .init(
                openSettings: { settingsWindow.show() },
                openPanel: { panel.show() },
                quickAdd: { quickAdd.show() }
            )
        )
        Log.app.info("launched")
    }
}
