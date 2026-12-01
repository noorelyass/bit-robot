import SwiftUI
import AppKit
import RobotKit

/// Text drawn with the robot's bitmap font, for headers and the robot's lines.
/// Rendered as a template image, so it takes the current foreground style.
struct PixelText: View {
    let text: String
    var scale: CGFloat = 2

    var body: some View {
        let image = PixelTextCache.image(for: text)
        Image(nsImage: image)
            .renderingMode(.template)
            .interpolation(.none)
            .resizable()
            .frame(width: image.size.width * scale, height: image.size.height * scale)
            .accessibilityLabel(text)
    }
}

@MainActor
enum PixelTextCache {
    private static var cache: [String: NSImage] = [:]
    private static let ink = Palette(id: .pastelBlue, outline: .black, body: .black, shade: .black,
                                     highlight: .black, face: .black, eye: .black, accent: .black,
                                     sparkle: .black, uiAccent: .black)

    static func image(for text: String) -> NSImage {
        if let cached = cache[text] { return cached }
        let normalized = BitmapFont.normalize(text)
        let width = max(1, BitmapFont.width(of: normalized))
        var grid = PixelGrid(width: width, height: BitmapFont.glyphHeight)
        BitmapFont.draw(normalized, into: &grid, x: 0, y: 0, slot: .eye)
        let cg = SpriteRenderer.makeImage(grid, palette: ink)
        let image = NSImage(cgImage: cg, size: NSSize(width: grid.width, height: grid.height))
        image.isTemplate = true
        if cache.count > 300 { cache.removeAll() }
        cache[text] = image
        return image
    }
}

/// A small sprite of the robot (resting pose) in the current palette.
struct RobotBadge: View {
    let palette: Palette
    var size: CGFloat = 28

    var body: some View {
        Image(nsImage: SpriteRenderer.previewImage(palette: palette))
            .interpolation(.none)
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A chunky pixel progress bar in the accent color.
struct PixelProgressBar: View {
    let progress: Double
    var segments = 20

    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<segments, id: \.self) { i in
                Rectangle()
                    .fill(Double(i) < progress * Double(segments) ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .frame(height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityValue("\(Int(progress * 100)) percent")
    }
}

/// A rounded "chip" for metadata like dates and tags.
struct Chip: View {
    let text: String
    var systemImage: String?
    var color: Color = .secondary

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(color)
        .padding(.horizontal, 5)
        .padding(.vertical, 1.5)
        .background(Capsule().fill(color.opacity(0.12)))
    }
}

/// Section header in the pixel font.
struct PixelSectionHeader: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack {
            PixelText(text: title, scale: 1.5)
                .foregroundStyle(.secondary)
            Spacer()
            if let trailing {
                Text(trailing).font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }
}

extension TaskPriority {
    var color: Color {
        switch self {
        case .high: return .red
        case .medium: return .orange
        case .low: return .blue
        case .none: return .secondary
        }
    }
}
