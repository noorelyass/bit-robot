import AppKit

/// The menu bar icon (a pixel robot head) and its menu.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let robot: RobotController
    private let brain: RobotBrain
    private let settings: AppSettings
    private let focus: FocusController
    private let actions: Actions

    struct Actions {
        var openSettings: () -> Void
        var openPanel: () -> Void
        var quickAdd: () -> Void
    }

    init(robot: RobotController, brain: RobotBrain, settings: AppSettings, focus: FocusController, actions: Actions) {
        self.robot = robot
        self.brain = brain
        self.settings = settings
        self.focus = focus
        self.actions = actions
        super.init()

        statusItem.button?.image = MenuBarIcon.make()
        statusItem.button?.toolTip = settings.displayName
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        // Remaining time next to the icon while a session runs.
        observeChanges { [weak self] in
            guard let self else { return }
            let f = self.focus
            let title: String
            switch f.status {
            case .idle: title = ""
            case .running: title = " " + FocusController.format(f.remaining)
            case .paused: title = " ⏸ " + FocusController.format(f.remaining)
            }
            self.statusItem.button?.title = title
            self.statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            self.statusItem.button?.imagePosition = .imageLeading
        }
    }

    // Rebuilt each time it opens so titles (robot name, Show/Hide) are current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let name = settings.displayName
        statusItem.button?.toolTip = name

        let toggle = robot.isRobotHidden ? "Show \(name)" : "Hide \(name)"
        menu.addItem(item(toggle, #selector(toggleRobot)))
        menu.addItem(item("Hide for 1 Hour", #selector(hideForAnHour), enabled: !robot.isRobotHidden))
        menu.addItem(.separator())
        menu.addItem(item("Open Today", #selector(openPanel)))
        menu.addItem(item("Quick Add…", #selector(quickAdd)))
        switch focus.status {
        case .idle:
            menu.addItem(item("Start Focus", #selector(toggleFocus)))
        case .running:
            menu.addItem(item("Pause Focus (\(FocusController.format(focus.remaining)))", #selector(toggleFocus)))
            menu.addItem(item("End Session", #selector(endFocus)))
        case .paused:
            menu.addItem(item("Resume Focus", #selector(toggleFocus)))
            menu.addItem(item("End Session", #selector(endFocus)))
        }
        let presenting = item("Presenting (stay quiet)", #selector(togglePresenting))
        presenting.state = brain.presentingManually ? .on : .off
        menu.addItem(presenting)
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        #if DEBUG
        menu.addItem(debugMenuItem())
        #endif
        menu.addItem(item("Quit", #selector(quit), key: "q"))
    }

    #if DEBUG
    /// Lets you preview every animation and some lines without waiting for real events.
    private func debugMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        sub.autoenablesItems = false
        for r in RobotAnimator.Reaction.allCases {
            let i = item("Play: \(r.rawValue)", #selector(debugReaction(_:)))
            i.representedObject = r.rawValue
            sub.addItem(i)
        }
        sub.addItem(.separator())
        for m in RobotAnimator.Mode.allCases {
            let i = item("Mode: \(m.rawValue)", #selector(debugMode(_:)))
            i.representedObject = m.rawValue
            i.state = robot.animator.mode == m ? .on : .off
            sub.addItem(i)
        }
        sub.addItem(.separator())
        sub.addItem(item("Say Something", #selector(debugSay)))
        sub.addItem(item("Walk Now", #selector(debugWalk)))
        let parent = NSMenuItem(title: "Debug", action: nil, keyEquivalent: "")
        parent.submenu = sub
        return parent
    }

    @objc private func debugReaction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let r = RobotAnimator.Reaction(rawValue: raw) else { return }
        brain.react(r)
    }

    @objc private func debugMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let m = RobotAnimator.Mode(rawValue: raw) else { return }
        brain.debugSetMode(m)
    }

    @objc private func debugSay() { brain.debugSayRandom() }
    @objc private func debugWalk() { robot.walkSoon() }
    #endif

    private func item(_ title: String, _ action: Selector?, key: String = "", enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.isEnabled = enabled && action != nil
        return item
    }

    @objc private func toggleRobot() { robot.setHidden(!robot.isRobotHidden) }
    @objc private func hideForAnHour() { robot.setHidden(true, for: 3600) }
    @objc private func showSettings() { actions.openSettings() }
    @objc private func openPanel() { actions.openPanel() }
    @objc private func quickAdd() { actions.quickAdd() }
    @objc private func toggleFocus() { brain.toggleFocus() }
    @objc private func endFocus() { focus.stop() }
    @objc private func togglePresenting() { brain.setPresenting(!brain.presentingManually) }
    @objc private func quit() { NSApp.terminate(nil) }
}

enum MenuBarIcon {
    /// 9 x 8 grid, each cell drawn as 2 x 2 points (so 4 x 4 device pixels on Retina).
    private static let grid = [
        "....#....",
        "....#....",
        "#########",
        "#.......#",
        "#.#...#.#",
        "#.......#",
        "#..###..#",
        "#########",
    ]

    static func make() -> NSImage {
        let cell: CGFloat = 2
        let size = NSSize(width: CGFloat(grid[0].count) * cell, height: CGFloat(grid.count) * cell)
        let image = NSImage(size: size, flipped: true) { _ in
            NSColor.black.setFill()
            for (y, row) in grid.enumerated() {
                for (x, ch) in row.enumerated() where ch == "#" {
                    NSRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell).fill()
                }
            }
            return true
        }
        image.isTemplate = true // macOS tints it for light/dark menu bars
        return image
    }
}
