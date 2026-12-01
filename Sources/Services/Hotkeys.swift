import KeyboardShortcuts

/// Global hotkeys (configurable in Settings → Shortcuts).
extension KeyboardShortcuts.Name {
    /// ⌃⌥Space by default (⌥⌘Space is taken by Finder's search window).
    static let quickAdd = Self("quickAdd", default: .init(.space, modifiers: [.control, .option]))
    static let togglePanel = Self("togglePanel")
    static let startFocus = Self("startFocus")
}
