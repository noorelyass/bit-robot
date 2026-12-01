import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var robot: RobotController?
    private var brain: RobotBrain?
    private var menuBar: MenuBarController?
    private var settingsWindow: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let settings = AppSettings.shared
        let palettes = PaletteProvider(settings: settings)

        let settingsWindow = SettingsWindowController(settings: settings, palettes: palettes)
        let robot = RobotController(settings: settings, palettes: palettes)
        let bubbles = BubbleController(palettes: palettes)
        let brain = RobotBrain(settings: settings, robot: robot, bubbles: bubbles)
        robot.onOpenSettings = { settingsWindow.show() }

        self.settingsWindow = settingsWindow
        self.robot = robot
        self.brain = brain
        self.menuBar = MenuBarController(robot: robot, brain: brain, settings: settings,
                                         openSettings: { settingsWindow.show() })
        Log.app.info("launched")
    }
}
