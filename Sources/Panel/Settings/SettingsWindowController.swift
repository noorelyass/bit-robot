import AppKit
import SwiftUI

/// Hosts the SwiftUI settings in a normal window. An agent app has to activate
/// itself first, or the window would open behind whatever you're using.
@MainActor
final class SettingsWindowController {
    private let settings: AppSettings
    private let palettes: PaletteProvider
    private let notifications: NotificationService
    private var window: NSWindow?
    var exportJSON: () -> Void = {}
    var exportCSV: () -> Void = {}

    init(settings: AppSettings, palettes: PaletteProvider, notifications: NotificationService) {
        self.settings = settings
        self.palettes = palettes
        self.notifications = notifications
    }

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(settings: settings, palettes: palettes, notifications: notifications, exportJSON: exportJSON, exportCSV: exportCSV))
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
