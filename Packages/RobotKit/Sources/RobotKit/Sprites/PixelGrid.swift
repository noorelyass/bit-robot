import Foundation

/// A small image made of palette indices (see `PaletteSlot`).
/// Row-major, top row first. Index 0 is transparent.
public struct PixelGrid: Hashable, Sendable {
    public let width: Int
    public let height: Int
    public private(set) var pixels: [UInt8]

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
        self.pixels = Array(repeating: 0, count: width * height)
    }

    // MARK: Parsing sprite art

    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case empty
        case ragged(row: Int, expected: Int, actual: Int)
        case unknownCharacter(Character, row: Int, column: Int)

        public var description: String {
            switch self {
            case .empty:
                return "sprite has no rows"
            case let .ragged(row, expected, actual):
                return "row \(row) is \(actual) wide, expected \(expected)"
            case let .unknownCharacter(ch, row, column):
                return "unknown character '\(ch)' at row \(row), column \(column)"
            }
        }
    }

    /// Parses rows of characters (see `PaletteSlot.character`) into a grid.
    public static func parse(_ rows: [String]) throws -> PixelGrid {
        guard let first = rows.first, !first.isEmpty else { throw ParseError.empty }
        let width = first.count
        var grid = PixelGrid(width: width, height: rows.count)
        for (y, row) in rows.enumerated() {
            guard row.count == width else {
                throw ParseError.ragged(row: y, expected: width, actual: row.count)
            }
            for (x, ch) in row.enumerated() {
                guard let slot = PaletteSlot(character: ch) else {
                    throw ParseError.unknownCharacter(ch, row: y, column: x)
                }
                grid.pixels[y * width + x] = slot.rawValue
            }
        }
        return grid
    }

    /// Parses sprite art that is known to be valid (it's covered by unit tests).
    public init(_ rows: [String]) {
        do {
            self = try PixelGrid.parse(rows)
        } catch {
            preconditionFailure("Bad sprite art: \(error)")
        }
    }

    // MARK: Access

    /// Out-of-bounds reads return transparent; out-of-bounds writes are ignored.
    public subscript(x: Int, y: Int) -> UInt8 {
        get {
            guard x >= 0, y >= 0, x < width, y < height else { return 0 }
            return pixels[y * width + x]
        }
        set {
            guard x >= 0, y >= 0, x < width, y < height else { return }
            pixels[y * width + x] = newValue
        }
    }

    public func isOpaque(x: Int, y: Int) -> Bool { self[x, y] != 0 }

    // MARK: Composition

    /// Draws `part` on top of this grid with its top-left at (x, y).
    /// Transparent pixels in `part` leave what's underneath.
    /// Returns how many opaque pixels fell outside the grid (tests use this to catch clipping).
    @discardableResult
    public mutating func stamp(_ part: PixelGrid, x originX: Int, y originY: Int) -> Int {
        var clipped = 0
        for y in 0..<part.height {
            for x in 0..<part.width {
                let value = part.pixels[y * part.width + x]
                guard value != 0 else { continue }
                let tx = originX + x, ty = originY + y
                if tx >= 0, ty >= 0, tx < width, ty < height {
                    pixels[ty * width + tx] = value
                } else {
                    clipped += 1
                }
            }
        }
        return clipped
    }

    /// Left-right mirror image.
    public func mirrored() -> PixelGrid {
        var out = PixelGrid(width: width, height: height)
        for y in 0..<height {
            for x in 0..<width {
                out.pixels[y * width + (width - 1 - x)] = pixels[y * width + x]
            }
        }
        return out
    }

    // MARK: Bounds

    /// Inclusive pixel bounds, top-down coordinates.
    public struct Bounds: Equatable, Sendable {
        public var minX: Int, minY: Int, maxX: Int, maxY: Int
        public init(minX: Int, minY: Int, maxX: Int, maxY: Int) {
            self.minX = minX; self.minY = minY; self.maxX = maxX; self.maxY = maxY
        }
        public var width: Int { maxX - minX + 1 }
        public var height: Int { maxY - minY + 1 }
    }

    /// Smallest box containing every non-transparent pixel, or nil if empty.
    public var opaqueBounds: Bounds? {
        var b: Bounds?
        for y in 0..<height {
            for x in 0..<width where pixels[y * width + x] != 0 {
                if var cur = b {
                    cur.minX = min(cur.minX, x); cur.maxX = max(cur.maxX, x)
                    cur.minY = min(cur.minY, y); cur.maxY = max(cur.maxY, y)
                    b = cur
                } else {
                    b = Bounds(minX: x, minY: y, maxX: x, maxY: y)
                }
            }
        }
        return b
    }
}
