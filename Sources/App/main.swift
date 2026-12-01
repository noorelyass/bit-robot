import AppKit

// Plain AppKit entry point. A SwiftUI `App` would want a main window scene,
// which an always-on-screen agent app doesn't have.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // matches LSUIElement = true in Info.plist
    app.run()
}
