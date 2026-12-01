import AppKit
import SwiftUI
import Observation
import RobotKit

/// Publishes the active palette. For "macOS Adaptive" it also follows
/// light/dark mode and the system accent color.
@MainActor
@Observable
final class PaletteProvider {
    private(set) var palette: Palette = .pastelBlue

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var appearanceObservation: NSKeyValueObservation?
    @ObservationIgnored private var accentObserver: NSObjectProtocol?

    init(settings: AppSettings) {
        self.settings = settings

        observeChanges { [weak self] in
            guard let self else { return }
            self.palette = Self.resolve(self.settings.paletteID)
        }

        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.systemColorsChanged() }
        }
        accentObserver = NotificationCenter.default.addObserver(
            forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemColorsChanged() }
        }
    }

    private func systemColorsChanged() {
        guard settings.paletteID == .adaptive else { return }
        palette = Self.resolve(.adaptive)
    }

    /// The concrete palette for an id, using current system colors for adaptive.
    static func resolve(_ id: PaletteID) -> Palette {
        if let fixed = Palette.fixed(id) { return fixed }
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return .adaptive(accent: RGBA(NSColor.controlAccentColor), isDark: isDark)
    }
}

extension RGBA {
    init(_ color: NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? .systemBlue
        func byte(_ v: CGFloat) -> UInt8 { UInt8((min(max(v, 0), 1) * 255).rounded()) }
        self.init(r: byte(c.redComponent), g: byte(c.greenComponent),
                  b: byte(c.blueComponent), a: byte(c.alphaComponent))
    }

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255,
                blue: CGFloat(b) / 255, alpha: CGFloat(a) / 255)
    }

    var color: Color { Color(nsColor: nsColor) }
}
