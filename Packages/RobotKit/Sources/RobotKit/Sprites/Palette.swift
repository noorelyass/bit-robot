import Foundation

/// Every sprite pixel stores one of these slots instead of a color,
/// so swapping palettes is just a lookup-table change.
public enum PaletteSlot: UInt8, CaseIterable, Sendable {
    case clear = 0
    case outline
    case body
    case shade
    case highlight
    case face
    case eye
    case accent
    case sparkle

    /// The character used for this slot in `SpriteArt`.
    public var character: Character {
        switch self {
        case .clear: return "."
        case .outline: return "O"
        case .body: return "B"
        case .shade: return "S"
        case .highlight: return "H"
        case .face: return "F"
        case .eye: return "E"
        case .accent: return "A"
        case .sparkle: return "W"
        }
    }

    public init?(character: Character) {
        guard let slot = PaletteSlot.allCases.first(where: { $0.character == character }) else { return nil }
        self = slot
    }
}

/// 8-bit sRGB color with straight (non-premultiplied) alpha.
public struct RGBA: Hashable, Sendable {
    public var r: UInt8, g: UInt8, b: UInt8, a: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    /// `RGBA(0xA9CBEF)`
    public init(_ hex: UInt32) {
        self.init(r: UInt8((hex >> 16) & 0xFF), g: UInt8((hex >> 8) & 0xFF), b: UInt8(hex & 0xFF))
    }

    public static let clear = RGBA(r: 0, g: 0, b: 0, a: 0)
    public static let white = RGBA(0xFFFFFF)
    public static let black = RGBA(0x000000)

    /// Linear blend: amount 0 = self, 1 = other.
    public func mixed(with other: RGBA, amount: Double) -> RGBA {
        let t = min(max(amount, 0), 1)
        func lerp(_ a: UInt8, _ b: UInt8) -> UInt8 {
            UInt8((Double(a) + (Double(b) - Double(a)) * t).rounded())
        }
        return RGBA(r: lerp(r, other.r), g: lerp(g, other.g), b: lerp(b, other.b), a: lerp(a, other.a))
    }
}

public enum PaletteID: String, CaseIterable, Codable, Sendable, Identifiable {
    case pastelBlue
    case mintPink
    case gameBoy
    case adaptive

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pastelBlue: return "Pastel Blue + Cream"
        case .mintPink: return "Mint + Pink"
        case .gameBoy: return "Retro Green"
        case .adaptive: return "macOS Adaptive"
        }
    }
}

public struct Palette: Hashable, Sendable {
    public let id: PaletteID
    /// Indexed by `PaletteSlot.rawValue`.
    private let colors: [RGBA]
    /// Accent color for the panel UI so it matches the robot.
    public let uiAccent: RGBA

    /// Labeled parameters so the compiler makes sure every palette defines every slot.
    public init(id: PaletteID,
                outline: RGBA, body: RGBA, shade: RGBA, highlight: RGBA,
                face: RGBA, eye: RGBA, accent: RGBA, sparkle: RGBA,
                uiAccent: RGBA) {
        self.id = id
        self.colors = [.clear, outline, body, shade, highlight, face, eye, accent, sparkle]
        self.uiAccent = uiAccent
    }

    public func color(_ index: UInt8) -> RGBA {
        Int(index) < colors.count ? colors[Int(index)] : .clear
    }

    public func color(_ slot: PaletteSlot) -> RGBA { color(slot.rawValue) }

    // MARK: Built-in palettes

    public static let pastelBlue = Palette(
        id: .pastelBlue,
        outline: RGBA(0x34405E), body: RGBA(0xA9CBEF), shade: RGBA(0x7C9FD0),
        highlight: RGBA(0xDCEBFA), face: RGBA(0xFFF3DA), eye: RGBA(0x34405E),
        accent: RGBA(0xFF9F94), sparkle: RGBA(0xFFE07A),
        uiAccent: RGBA(0x6F9BD6)
    )

    public static let mintPink = Palette(
        id: .mintPink,
        outline: RGBA(0x2F5249), body: RGBA(0xA6E3C9), shade: RGBA(0x72C2A2),
        highlight: RGBA(0xD6F6E8), face: RGBA(0xFFDCE6), eye: RGBA(0x2F5249),
        accent: RGBA(0xFF7FA3), sparkle: RGBA(0xFFF1A8),
        uiAccent: RGBA(0xE8779A)
    )

    /// The four classic handheld shades.
    public static let gameBoy: Palette = {
        let darkest = RGBA(0x0F380F), dark = RGBA(0x306230)
        let light = RGBA(0x8BAC0F), lightest = RGBA(0x9BBC0F)
        return Palette(
            id: .gameBoy,
            outline: darkest, body: light, shade: dark, highlight: lightest,
            face: lightest, eye: darkest, accent: dark, sparkle: lightest,
            uiAccent: dark
        )
    }()

    /// Built from the system accent color. In dark mode the face screen goes dark
    /// and the eyes glow; in light mode it's a light screen with dark eyes.
    public static func adaptive(accent: RGBA, isDark: Bool) -> Palette {
        let accent = RGBA(r: accent.r, g: accent.g, b: accent.b) // ignore accent alpha
        if isDark {
            return Palette(
                id: .adaptive,
                outline: RGBA(0x16161A),
                body: accent.mixed(with: .white, amount: 0.35),
                shade: accent.mixed(with: .black, amount: 0.1),
                highlight: accent.mixed(with: .white, amount: 0.65),
                face: RGBA(0x26262B),
                eye: accent.mixed(with: .white, amount: 0.7),
                accent: accent.mixed(with: .white, amount: 0.15),
                sparkle: .white,
                uiAccent: accent
            )
        } else {
            return Palette(
                id: .adaptive,
                outline: RGBA(0x2B2B30),
                body: accent.mixed(with: .white, amount: 0.55),
                shade: accent.mixed(with: .white, amount: 0.3),
                highlight: accent.mixed(with: .white, amount: 0.8),
                face: RGBA(0xF7F7F9),
                eye: RGBA(0x2B2B30),
                accent: accent,
                sparkle: RGBA(0xFFE07A),
                uiAccent: accent
            )
        }
    }

    /// The palette for a fixed id. Adaptive needs live system colors, so it returns nil.
    public static func fixed(_ id: PaletteID) -> Palette? {
        switch id {
        case .pastelBlue: return .pastelBlue
        case .mintPink: return .mintPink
        case .gameBoy: return .gameBoy
        case .adaptive: return nil
        }
    }
}
