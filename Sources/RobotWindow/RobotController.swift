import AppKit
import RobotKit

/// Owns the robot window: rendering, dragging, edge snapping, position memory,
/// click-through, wandering, cursor-watching, multi-display handling, and
/// pausing animation when nobody can see it.
///
/// Behavior decisions (what to say, when to celebrate) live in RobotBrain.
@MainActor
final class RobotController: NSObject, RobotViewDelegate {
    // Hooks for RobotBrain and the menus.
    var onClick: (() -> Void)?
    var onDragStart: (() -> Void)?
    var onDrop: (() -> Void)?
    var onMove: (() -> Void)?
    var onVisibilityChange: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    /// Extra right-click menu items supplied by the brain (e.g. habit check-ins later).
    var contextMenuProvider: ((NSMenu) -> Void)?

    let animator = RobotAnimator()
    /// Reasons wandering is paused right now (panel open, meeting...).
    private var wanderBlockers = Set<String>()
    var wanderSuppressed: Bool { !wanderBlockers.isEmpty }

    func setWanderBlocked(_ blocked: Bool, reason: String) {
        if blocked { wanderBlockers.insert(reason) } else { wanderBlockers.remove(reason) }
    }

    private let settings: AppSettings
    private let palettes: PaletteProvider
    private let positions = PositionStore()
    private let renderer: SpriteRenderer
    private let power = PowerMonitor()
    private let wanderer = Wanderer()
    private let panel: FloatingPanel
    private let robotView: RobotView

    /// Points per sprite pixel currently applied to the window.
    private var appliedScale: Int
    private var scale: CGFloat { CGFloat(appliedScale) }

    private var currentKey: SpriteFrames.Key?
    private var currentGrid = PixelGrid(width: SpriteFrames.width, height: SpriteFrames.height)
    private(set) var edge: DockEdge = .floor

    // Dragging
    private var mouseDownAt: NSPoint?
    private var dragStartOrigin: NSPoint = .zero
    private(set) var isDragging = false

    // Wandering and gaze
    private var lastTick = Date()
    private var walkAccumulator: Double = 0
    private var wasWalking = false
    private var lastCursorNear = Date.distantPast

    // Visibility and pausing
    private enum PauseReason: String {
        case hidden, screensAsleep, locked, systemAsleep, occluded
    }
    private var pauseReasons: Set<PauseReason> = [] {
        didSet { if pauseReasons != oldValue { updateTimer() } }
    }
    private var frameTimer: Timer?
    private var unhideTimer: Timer?
    private(set) var isRobotHidden = false

    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var mouseMonitors: [Any] = []

    init(settings: AppSettings, palettes: PaletteProvider) {
        self.settings = settings
        self.palettes = palettes
        self.renderer = SpriteRenderer(palette: palettes.palette)
        self.appliedScale = settings.robotSize.scale

        let frame = NSRect(origin: .zero, size: Self.windowSize(scale: appliedScale))
        panel = FloatingPanel(contentRect: frame)
        robotView = RobotView(frame: frame)
        super.init()

        robotView.delegate = self
        panel.contentView = robotView

        renderFrame(force: true)
        restorePosition()
        panel.orderFrontRegardless()

        installMouseTracking()
        installSystemObservers()
        observeSettings()
        power.onChange = { [weak self] in self?.updateTimer() }
        updateTimer()
    }

    private static func windowSize(scale: Int) -> NSSize {
        NSSize(width: SpriteFrames.width * scale, height: SpriteFrames.height * scale)
    }

    // MARK: - Public geometry

    /// The robot's body on screen (resting pose), for anchoring bubbles and panels.
    var contentFrame: NSRect { contentRect(forWindowOrigin: panel.frame.origin) }

    var currentScreen: NSScreen? { screen(for: contentFrame) }

    // MARK: - Tick

    private func tick() {
        let now = Date()
        let dt = min(now.timeIntervalSince(lastTick), 0.25)
        lastTick = now
        updateGaze(now: now)
        updateWandering(now: now, dt: dt)
        renderFrame()
        updateTimer() // frame rate may need to change (walking, reactions)
    }

    private func renderFrame(force: Bool = false) {
        let key = animator.frame(at: Date())
        guard force || key != currentKey else { return } // most ticks change nothing
        currentKey = key
        currentGrid = renderer.grid(for: key)
        robotView.show(renderer.image(for: key))
        // Pixels under a still cursor may have changed (e.g. the head bobbed).
        updateMousePassthrough()
    }

    /// Re-render now (after the brain changes mode or plays a reaction).
    func refresh() {
        renderFrame(force: true)
        updateTimer()
    }

    private var frameInterval: TimeInterval {
        let fast = animator.wantsFastFrames(at: Date())
        switch (power.isOnBattery, fast) {
        case (false, false): return 1.0 / 8
        case (false, true): return 1.0 / 12
        case (true, false): return 1.0 / 4
        case (true, true): return 1.0 / 8
        }
    }

    /// One timer for all animation. It's stopped entirely (not just skipped)
    /// whenever the robot can't be seen, so idle CPU is ~0.
    private func updateTimer() {
        guard pauseReasons.isEmpty else {
            if frameTimer != nil {
                frameTimer?.invalidate()
                frameTimer = nil
                let reasons = pauseReasons.map(\.rawValue).sorted().joined(separator: ",")
                Log.timer.debug("animation paused: \(reasons, privacy: .public)")
            }
            return
        }
        let interval = frameInterval
        if let t = frameTimer, abs(t.timeInterval - interval) < 0.0001 { return }
        frameTimer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = interval * 0.2 // lets macOS coalesce wakeups
        RunLoop.main.add(t, forMode: .common) // keep animating during menu tracking
        frameTimer = t
        lastTick = Date()
    }

    // MARK: - Wandering

    private var dockingArea: NSRect? {
        currentScreen.map { EdgeSnapper.dockingArea(for: $0.visibleFrame) }
    }

    private func updateWandering(now: Date, dt: TimeInterval) {
        guard let area = dockingArea else { return }
        let content = contentFrame
        let canWander = settings.wanderingEnabled
            && edge == .floor
            && !isDragging
            && !isRobotHidden
            && !wanderSuppressed
            && animator.allowsWandering(at: now)
            && now.timeIntervalSince(lastCursorNear) > 3

        // Don't plan walks that pass under a cursor hovering low on the screen.
        let mouse = NSEvent.mouseLocation
        let avoidX: CGFloat? = mouse.y < area.minY + content.height + 120 ? mouse.x : nil

        let decision = wanderer.update(now: now, canWander: canWander, x: content.minX, width: content.width,
                                   area: area, avoidX: avoidX, stepSize: scale)
        switch decision {
        case .walk(let dir):
            animator.motion = .walking(dir: dir)
            animator.idleLook = nil
            walkAccumulator += dt * settings.wanderSpeed.pixelsPerSecond
            // Move in whole sprite pixels so the art stays on the pixel grid.
            while walkAccumulator >= 1 {
                walkAccumulator -= 1
                nudge(by: CGFloat(dir) * scale, in: area)
                animator.walkStep += 1
            }
        case .sit:
            animator.motion = .sitting
        case .stand(let look):
            animator.motion = .standing
            animator.idleLook = look
            walkAccumulator = 0
        }

        let walking = wanderer.isWalking
        if wasWalking && !walking { saveCurrentPlacement() }
        wasWalking = walking
    }

    private func nudge(by dx: CGFloat, in area: NSRect) {
        var content = contentFrame.offsetBy(dx: dx, dy: 0)
        content = EdgeSnapper.clamp(content, into: area)
        panel.setFrameOrigin(windowOrigin(forContent: content))
        onMove?()
    }

    /// Debug: start a walk right away.
    func walkSoon() { wanderer.walkSoon() }

    // MARK: - Gaze

    /// Looks at the cursor when it's nearby, and remembers when it was last near
    /// so wandering can pause ("stops and looks at the cursor").
    private func updateGaze(now: Date) {
        guard !isDragging, panel.isVisible else { animator.gaze = nil; return }
        let m = NSEvent.mouseLocation
        let r = contentFrame
        let dx = m.x < r.minX ? r.minX - m.x : (m.x > r.maxX ? m.x - r.maxX : 0)
        let dy = m.y < r.minY ? r.minY - m.y : (m.y > r.maxY ? m.y - r.maxY : 0)
        if hypot(dx, dy) < 140 {
            lastCursorNear = now
            let third = r.width / 3
            let gx = m.x < r.minX + third ? -1 : (m.x > r.maxX - third ? 1 : 0)
            let gy = m.y > r.maxY - r.height * 0.25 ? -1 : (m.y < r.minY ? 1 : 0)
            animator.gaze = .init(x: gx, y: gy)
        } else if now.timeIntervalSince(lastCursorNear) > 0.8 {
            animator.gaze = nil
        }
    }

    // MARK: - Settings

    private func observeSettings() {
        observeChanges { [weak self] in
            guard let self else { return }
            self.renderer.palette = self.palettes.palette
            self.renderFrame(force: true)
        }
        observeChanges { [weak self] in
            guard let self else { return }
            self.applySize(self.settings.robotSize)
        }
    }

    /// Resizes the window, keeping the robot's feet where they were.
    private func applySize(_ size: RobotSize) {
        guard size.scale != appliedScale else { return }
        let oldContent = contentFrame
        appliedScale = size.scale

        let inset = contentInset
        let newContent = NSRect(x: oldContent.midX - inset.width / 2, y: oldContent.minY,
                                width: inset.width, height: inset.height)
        panel.setFrame(NSRect(origin: windowOrigin(forContent: newContent),
                              size: Self.windowSize(scale: appliedScale)), display: true)
        snapToNearestEdge(animated: false)
    }

    // MARK: - Click-through

    /// macOS can't make part of a window click-through, so we watch the cursor and
    /// toggle `ignoresMouseEvents`: off when it's over an opaque robot pixel,
    /// on everywhere else so clicks fall through to the app underneath.
    ///
    /// We need two monitors: while ignoring events, the cursor's moves only reach a
    /// *global* monitor; once we accept events, they only reach a *local* one.
    /// Global mouse-moved monitors don't require Accessibility permission.
    private func installMouseTracking() {
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMousePassthrough() }
        }) {
            mouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.updateMousePassthrough() }
            return event
        }) {
            mouseMonitors.append(local)
        }
    }

    private func updateMousePassthrough() {
        if isDragging { return setPassthrough(false) }
        let mouse = NSEvent.mouseLocation
        let frame = panel.frame
        guard panel.isVisible, frame.contains(mouse) else { return setPassthrough(true) }
        let px = Int((mouse.x - frame.minX) / scale)
        // Screen y goes up, sprite rows go down.
        let py = SpriteFrames.height - 1 - Int((mouse.y - frame.minY) / scale)
        setPassthrough(!currentGrid.isOpaque(x: px, y: py))
    }

    private func setPassthrough(_ ignore: Bool) {
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
    }

    // MARK: - Mouse

    func robotMouseDown(_ event: NSEvent) {
        mouseDownAt = NSEvent.mouseLocation
        dragStartOrigin = panel.frame.origin
        isDragging = false
    }

    func robotMouseDragged(_ event: NSEvent) {
        guard let start = mouseDownAt else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - start.x, dy = now.y - start.y
        if !isDragging {
            guard hypot(dx, dy) > 3 else { return } // tiny wobble still counts as a click
            isDragging = true
            animator.isDragged = true
            animator.motion = .standing
            renderFrame(force: true)
            updateTimer()
            onDragStart?()
        }
        panel.setFrameOrigin(NSPoint(x: round(dragStartOrigin.x + dx), y: round(dragStartOrigin.y + dy)))
        onMove?()
    }

    func robotMouseUp(_ event: NSEvent) {
        defer { mouseDownAt = nil }
        if isDragging {
            isDragging = false
            animator.isDragged = false
            renderFrame(force: true)
            snapToNearestEdge(animated: true)
            onDrop?()
        } else {
            onClick?()
        }
    }

    func robotRightMouseDown(_ event: NSEvent) {
        NSMenu.popUpContextMenu(makeContextMenu(), with: event, for: robotView)
    }

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        contextMenuProvider?(menu)
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        menu.addItem(withTitle: "Hide for 1 Hour", action: #selector(hideForAnHour), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: "").target = self
        return menu
    }

    @objc private func hideForAnHour() { setHidden(true, for: 3600) }
    @objc private func openSettings() { onOpenSettings?() }

    // MARK: - Show / hide

    func setHidden(_ hidden: Bool, for duration: TimeInterval? = nil) {
        unhideTimer?.invalidate()
        unhideTimer = nil
        isRobotHidden = hidden
        if hidden {
            panel.orderOut(nil)
            pauseReasons.insert(.hidden)
            if let duration {
                unhideTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.setHidden(false) }
                }
            }
        } else {
            restorePosition() // displays may have changed while hidden
            panel.orderFrontRegardless()
            pauseReasons.remove(.hidden)
            renderFrame(force: true)
        }
        onVisibilityChange?()
    }

    /// See-through mode (e.g. during calendar events).
    func setDimmed(_ dimmed: Bool) {
        panel.animator().alphaValue = dimmed ? 0.4 : 1
    }

    // MARK: - Geometry

    /// The robot's resting pixels inside the window, in window coordinates
    /// (origin bottom-left). Snapping uses this so the feet touch the floor,
    /// not the transparent margin of the canvas.
    private var contentInset: NSRect {
        let b = SpriteFrames.restingBounds
        return NSRect(x: CGFloat(b.minX) * scale,
                      y: CGFloat(SpriteFrames.height - 1 - b.maxY) * scale,
                      width: CGFloat(b.width) * scale,
                      height: CGFloat(b.height) * scale)
    }

    private func contentRect(forWindowOrigin origin: NSPoint) -> NSRect {
        contentInset.offsetBy(dx: origin.x, dy: origin.y)
    }

    /// Whole-point origins keep every sprite pixel aligned to the screen's pixel grid.
    private func windowOrigin(forContent rect: NSRect) -> NSPoint {
        NSPoint(x: round(rect.minX - contentInset.minX), y: round(rect.minY - contentInset.minY))
    }

    private func snapToNearestEdge(animated: Bool) {
        let content = contentFrame
        guard let screen = screen(for: content) else { return }
        // visibleFrame excludes the menu bar and a visible Dock; then add padding.
        let area = EdgeSnapper.dockingArea(for: screen.visibleFrame)
        let result = EdgeSnapper.snap(content, in: area)
        edge = result.edge
        move(to: windowOrigin(forContent: result.rect), animated: animated)
        positions.save(Placement.from(content: result.rect, in: area, edge: result.edge), for: screen.displayKey)
        Log.ui.debug("snapped to \(result.edge.rawValue, privacy: .public)")
    }

    private func saveCurrentPlacement() {
        guard let screen = currentScreen else { return }
        let area = EdgeSnapper.dockingArea(for: screen.visibleFrame)
        positions.save(Placement.from(content: contentFrame, in: area, edge: edge), for: screen.displayKey)
    }

    /// Puts the robot back where it was saved for the best available display.
    /// Called at launch, on wake, and whenever displays are added, removed or rearranged.
    private func restorePosition() {
        guard let screen = targetScreen() else { return } // no screens (e.g. mid clamshell switch)
        let area = EdgeSnapper.dockingArea(for: screen.visibleFrame)
        let placement = positions.placement(for: screen.displayKey) ?? .default
        let rect = placement.rect(size: contentInset.size, in: area)
        edge = placement.edge
        move(to: windowOrigin(forContent: rect), animated: false)
        Log.ui.info("placed on \(screen.localizedName, privacy: .public) edge=\(placement.edge.rawValue, privacy: .public)")
    }

    private func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        if let preferred = positions.preferredDisplay,
           let screen = screens.first(where: { $0.displayKey == preferred }) {
            return screen
        }
        return screen(for: contentFrame) ?? NSScreen.main ?? screens.first
    }

    /// The screen a rect is on: the one containing its center, else the one it
    /// overlaps most, else the nearest.
    private func screen(for rect: NSRect) -> NSScreen? {
        let screens = NSScreen.screens
        let center = NSPoint(x: rect.midX, y: rect.midY)
        if let s = screens.first(where: { $0.frame.contains(center) }) { return s }
        func overlap(_ s: NSScreen) -> CGFloat {
            let i = s.frame.intersection(rect)
            return i.isNull ? 0 : i.width * i.height
        }
        if let s = screens.max(by: { overlap($0) < overlap($1) }), overlap(s) > 0 { return s }
        func distance(_ s: NSScreen) -> CGFloat {
            hypot(s.frame.midX - center.x, s.frame.midY - center.y)
        }
        return screens.min(by: { distance($0) < distance($1) })
    }

    private func move(to origin: NSPoint, animated: Bool) {
        let target = NSRect(origin: origin, size: panel.frame.size)
        guard target != panel.frame else { return }
        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: false)
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    self?.updateMousePassthrough()
                    self?.onMove?()
                }
            })
        } else {
            panel.setFrame(target, display: false)
            updateMousePassthrough()
            onMove?()
        }
    }

    // MARK: - System events

    private func installSystemObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let local = NotificationCenter.default

        func on(_ center: NotificationCenter, _ name: Notification.Name, object: Any? = nil,
                _ handler: @escaping @MainActor (RobotController) -> Void) {
            let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    handler(self)
                }
            }
            observers.append((center, token))
        }

        // Display sleep / wake
        on(workspace, NSWorkspace.screensDidSleepNotification) { $0.pauseReasons.insert(.screensAsleep) }
        on(workspace, NSWorkspace.screensDidWakeNotification) { $0.pauseReasons.remove(.screensAsleep) }

        // System sleep / wake. Displays may have changed while asleep.
        on(workspace, NSWorkspace.willSleepNotification) { $0.pauseReasons.insert(.systemAsleep) }
        on(workspace, NSWorkspace.didWakeNotification) {
            $0.pauseReasons.remove(.systemAsleep)
            $0.restorePosition()
        }

        // Screen lock (undocumented but long-standing distributed notifications)
        on(distributed, Notification.Name("com.apple.screenIsLocked")) { $0.pauseReasons.insert(.locked) }
        on(distributed, Notification.Name("com.apple.screenIsUnlocked")) { $0.pauseReasons.remove(.locked) }

        // Monitors plugged/unplugged, resolution or arrangement changed, Dock moved/resized.
        on(local, NSApplication.didChangeScreenParametersNotification) {
            Log.ui.info("screen parameters changed, \(NSScreen.screens.count) screen(s)")
            $0.restorePosition()
        }

        // Fully covered (screen saver, etc.)
        on(local, NSWindow.didChangeOcclusionStateNotification, object: panel) {
            if $0.panel.occlusionState.contains(.visible) {
                $0.pauseReasons.remove(.occluded)
            } else {
                $0.pauseReasons.insert(.occluded)
            }
        }

        // Belt and braces: make sure we're still in front after a Space switch.
        on(workspace, NSWorkspace.activeSpaceDidChangeNotification) {
            if !$0.isRobotHidden { $0.panel.orderFrontRegardless() }
        }
    }
}
