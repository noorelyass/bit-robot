import AppKit
import RobotKit

/// Turns sprite frames into CGImages for the active palette, with caching.
/// Each image is the native 32 x 32 size; scaling happens in the layer with
/// nearest-neighbor filtering so it stays crisp at any integer size.
@MainActor
final class SpriteRenderer {
    var palette: Palette {
        didSet { if palette != oldValue { imageCache.removeAll() } }
    }

    private var gridCache: [SpriteFrames.Key: PixelGrid] = [:]
    private var imageCache: [SpriteFrames.Key: CGImage] = [:]

    init(palette: Palette) {
        self.palette = palette
    }

    func grid(for key: SpriteFrames.Key) -> PixelGrid {
        if let g = gridCache[key] { return g }
        let g = SpriteFrames.compose(key)
        gridCache[key] = g
        return g
    }

    func image(for key: SpriteFrames.Key) -> CGImage {
        if let img = imageCache[key] { return img }
        let img = Self.makeImage(grid(for: key), palette: palette)
        imageCache[key] = img
        return img
    }

    static func makeImage(_ grid: PixelGrid, palette: Palette) -> CGImage {
        var bytes = [UInt8](repeating: 0, count: grid.width * grid.height * 4)
        for (i, index) in grid.pixels.enumerated() where index != 0 {
            let c = palette.color(index)
            let a = UInt16(c.a)
            // CGImage wants premultiplied alpha.
            bytes[i * 4 + 0] = UInt8(UInt16(c.r) * a / 255)
            bytes[i * 4 + 1] = UInt8(UInt16(c.g) * a / 255)
            bytes[i * 4 + 2] = UInt8(UInt16(c.b) * a / 255)
            bytes[i * 4 + 3] = c.a
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(
            width: grid.width, height: grid.height,
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: grid.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
    }

    /// A still image of the resting robot, for Settings previews.
    static func previewImage(palette: Palette) -> NSImage {
        let cg = makeImage(SpriteFrames.compose(.resting), palette: palette)
        // Crop off the headroom so previews show just the 32 x 32 robot.
        let rect = CGRect(x: 0, y: SpriteFrames.headroom, width: SpriteFrames.width,
                          height: SpriteFrames.height - SpriteFrames.headroom)
        let cropped = cg.cropping(to: rect) ?? cg
        return NSImage(cgImage: cropped, size: NSSize(width: cropped.width, height: cropped.height))
    }
}
