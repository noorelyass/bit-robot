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
    private var window: NSWindow?
    var exportJSON: () -> Void = {}
    var exportCSV: () -> Void = {}

    init(settings: AppSettings, palettes: PaletteProvider, notifications: NotificationService, calendar: CalendarService, sync: NotionSyncEngine) {
        self.sync = sync
        self.settings = settings
        self.palettes = palettes
        self.notifications = notifications
        self.calendar = calendar
    }

    func show() {
        if window == nil, let ai {
            let host = NSHostingController(rootView: SettingsView(settings: settings, palettes: palettes, notifications: notifications, calendar: calendar, sync: sync, ai: ai, exportJSON: exportJSON, exportCSV: exportCSV))
            let w = NSWindow(contentViewController: host)
            w.title = "Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
