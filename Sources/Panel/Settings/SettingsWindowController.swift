import AppKit
import SwiftUI

/// Hosts the SwiftUI settings in a normal window. An agent app has to activate
/// itself first, or the window would open behind whatever you're using.
@MainActor
final class SettingsWindowController {
    private let settings: AppSettings
    private let palettes: PaletteProvider
    private let notifications: NotificationService
    private let calendar: CalendarService
    private let sync: NotionSyncEngine
    var ai: AIService?
    var actions = SettingsActions()
    private var window: NSWindow?

    init(settings: AppSettings, palettes: PaletteProvider, notifications: NotificationService,
         calendar: CalendarService, sync: NotionSyncEngine) {
        self.settings = settings
        self.palettes = palettes
        self.notifications = notifications
        self.calendar = calendar
        self.sync = sync
    }

    func show() {
        if window == nil, let ai {
            let view = SettingsView(settings: settings, palettes: palettes, notifications: notifications,
                                    calendar: calendar, sync: sync, ai: ai, actions: actions)
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = "\(settings.displayName) Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }
}
