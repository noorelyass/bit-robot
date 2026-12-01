import Foundation

/// A tiny pixel font drawn in code (no font files, no license to track).
///
/// Glyphs are 7 rows tall: rows 0-4 are the cap height (row 4 sits on the
/// baseline), rows 5-6 are for descenders (g, j, p, q, y, comma).
/// Lowercase letters use rows 1-4. Width varies per glyph. `#` = ink.
public enum BitmapFont {
    public static let glyphHeight = 7
    public static let letterSpacing = 1
    public static let lineSpacing = 2
    public static var lineHeight: Int { glyphHeight + lineSpacing }

    struct Glyph {
        let width: Int
        /// [row][column]
        let ink: [[Bool]]
    }

    // MARK: Glyph art

    static let art: [Character: [String]] = [
        // Lowercase
        "a": ["....", ".###", "#..#", "#..#", ".###"],
        "b": ["#...", "###.", "#..#", "#..#", "###."],
        "c": ["...", ".##", "#..", "#..", ".##"],
        "d": ["...#", ".###", "#..#", "#..#", ".###"],
        "e": ["....", ".##.", "####", "#...", ".###"],
        "f": [".##", "#..", "##.", "#..", "#.."],
        "g": ["....", ".###", "#..#", "#..#", ".###", "...#", "###."],
        "h": ["#...", "###.", "#..#", "#..#", "#..#"],
        "i": ["#", ".", "#", "#", "#"],
        "j": [".#", "..", ".#", ".#", ".#", ".#", "#."],
        "k": ["#..", "#..", "#.#", "##.", "#.#"],
        "l": ["#.", "#.", "#.", "#.", ".#"],
        "m": [".....", "####.", "#.#.#", "#.#.#", "#.#.#"],
        "n": ["....", "###.", "#..#", "#..#", "#..#"],
        "o": ["....", ".##.", "#..#", "#..#", ".##."],
        "p": ["....", "###.", "#..#", "#..#", "###.", "#...", "#..."],
        "q": ["....", ".###", "#..#", "#..#", ".###", "...#", "...#"],
        "r": ["....", "#.##", "##..", "#...", "#..."],
        "s": ["....", ".###", "##..", "..##", "###."],
        "t": ["#..", "###", "#..", "#..", ".##"],
        "u": ["....", "#..#", "#..#", "#..#", ".###"],
        "v": ["...", "#.#", "#.#", "#.#", ".#."],
        "w": [".....", "#...#", "#.#.#", "#.#.#", ".#.#."],
        "x": ["....", "#..#", ".##.", ".##.", "#..#"],
        "y": ["....", "#..#", "#..#", "#..#", ".###", "...#", "###."],
        "z": ["....", "####", "..#.", ".#..", "####"],

        // Uppercase
        "A": [".##.", "#..#", "####", "#..#", "#..#"],
        "B": ["###.", "#..#", "###.", "#..#", "###."],
        "C": [".###", "#...", "#...", "#...", ".###"],
        "D": ["###.", "#..#", "#..#", "#..#", "###."],
        "E": ["####", "#...", "###.", "#...", "####"],
        "F": ["####", "#...", "###.", "#...", "#..."],
        "G": [".###", "#...", "#.##", "#..#", ".###"],
        "H": ["#..#", "#..#", "####", "#..#", "#..#"],
        "I": ["###", ".#.", ".#.", ".#.", "###"],
        "J": ["...#", "...#", "...#", "#..#", ".##."],
        "K": ["#..#", "#.#.", "##..", "#.#.", "#..#"],
        "L": ["#...", "#...", "#...", "#...", "####"],
        "M": ["#...#", "##.##", "#.#.#", "#...#", "#...#"],
        "N": ["#..#", "##.#", "#.##", "#..#", "#..#"],
        "O": [".##.", "#..#", "#..#", "#..#", ".##."],
        "P": ["###.", "#..#", "###.", "#...", "#..."],
        "Q": [".##.", "#..#", "#..#", "#.#.", ".#.#"],
        "R": ["###.", "#..#", "###.", "#.#.", "#..#"],
        "S": [".###", "#...", ".##.", "...#", "###."],
        "T": ["###", ".#.", ".#.", ".#.", ".#."],
        "U": ["#..#", "#..#", "#..#", "#..#", ".##."],
        "V": ["#.#", "#.#", "#.#", "#.#", ".#."],
        "W": ["#...#", "#...#", "#.#.#", "##.##", "#...#"],
        "X": ["#..#", "#..#", ".##.", "#..#", "#..#"],
        "Y": ["#.#", "#.#", ".#.", ".#.", ".#."],
        "Z": ["####", "...#", ".##.", "#...", "####"],

        // Digits
        "0": ["###", "#.#", "#.#", "#.#", "###"],
        "1": [".#.", "##.", ".#.", ".#.", "###"],
        "2": ["###", "..#", "###", "#..", "###"],
        "3": ["###", "..#", ".##", "..#", "###"],
        "4": ["#.#", "#.#", "###", "..#", "..#"],
        "5": ["###", "#..", "###", "..#", "###"],
        "6": ["###", "#..", "###", "#.#", "###"],
        "7": ["###", "..#", ".#.", ".#.", ".#."],
        "8": ["###", "#.#", "###", "#.#", "###"],
        "9": ["###", "#.#", "###", "..#", "###"],

        // Punctuation
        " ": ["..", "..", "..", "..", ".."],
        ".": [".", ".", ".", ".", "#"],
        ",": ["..", "..", "..", "..", ".#", "#."],
        "!": ["#", "#", "#", ".", "#"],
        "?": ["##.", "..#", ".#.", "...", ".#."],
        "'": ["#", "#", ".", ".", "."],
        "\"": ["#.#", "#.#", "...", "...", "..."],
        ":": [".", ".", "#", ".", "#"],
        ";": ["..", "..", ".#", "..", ".#", "#."],
        "-": ["...", "...", "###", "...", "..."],
        "+": ["...", ".#.", "###", ".#.", "..."],
        "/": ["..#", "..#", ".#.", "#..", "#.."],
        "(": [".#", "#.", "#.", "#.", ".#"],
        ")": ["#.", ".#", ".#", ".#", "#."],
        "[": ["##", "#.", "#.", "#.", "##"],
        "]": ["##", ".#", ".#", ".#", "##"],
        "%": ["#.#", "..#", ".#.", "#..", "#.#"],
        "#": [".#.#.", "#####", ".#.#.", "#####", ".#.#."],
        "&": [".#..", "#.#.", ".#..", "#.#.", ".#.#"],
        "*": ["...", "#.#", ".#.", "#.#", "..."],
        "=": ["...", "###", "...", "###", "..."],
        "<": ["..#", ".#.", "#..", ".#.", "..#"],
        ">": ["#..", ".#.", "..#", ".#.", "#.."],
        "_": ["...", "...", "...", "...", "...", "###"],
    ]

    static let glyphs: [Character: Glyph] = {
        var out: [Character: Glyph] = [:]
        for (ch, rows) in art {
            let width = rows.first?.count ?? 0
            var ink = rows.map { row in row.map { $0 == "#" } }
            while ink.count < glyphHeight { ink.append(Array(repeating: false, count: width)) }
            out[ch] = Glyph(width: width, ink: ink)
        }
        return out
    }()

    // MARK: Text helpers

    public static func canRender(_ ch: Character) -> Bool { glyphs[ch] != nil }

    /// Replaces typographic characters with ones the font has, strips accents,
    /// and turns anything else into "?".
    public static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        var out = ""
        for ch in folded {
            switch ch {
            case "\u{2018}", "\u{2019}", "`": out.append("'")
            case "\u{201C}", "\u{201D}": out.append("\"")
            case "\u{2013}", "\u{2014}": out.append("-")
            case "\u{2026}": out.append("...")
            case "\n", "\t": out.append(" ")
            default: out.append(glyphs[ch] != nil ? ch : "?")
            }
        }
        return out
    }

    /// Width in pixels of already-normalized text.
    public static func width(of text: String) -> Int {
        var w = 0
        for ch in text { w += (glyphs[ch]?.width ?? 0) + letterSpacing }
        return max(0, w - letterSpacing)
    }

    /// Greedy word wrap. Words longer than a line are broken mid-word.
    public static func wrap(_ text: String, maxWidth: Int) -> [String] {
        let words = normalize(text).split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var lines: [String] = []
        var current = ""
        for var word in words {
            // Break overlong words.
            while width(of: word) > maxWidth {
                var head = ""
                for ch in word {
                    if width(of: head + String(ch)) > maxWidth { break }
                    head.append(ch)
                }
                if head.isEmpty { head = String(word.first!) }
                if !current.isEmpty { lines.append(current); current = "" }
                lines.append(head)
                word.removeFirst(head.count)
            }
            if word.isEmpty { continue }
            let candidate = current.isEmpty ? word : current + " " + word
            if width(of: candidate) <= maxWidth {
                current = candidate
            } else {
                lines.append(current)
                current = word
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines.isEmpty ? [""] : lines
    }

    /// Draws normalized text with its top-left at (x, y) using the given palette slot.
    public static func draw(_ text: String, into grid: inout PixelGrid, x: Int, y: Int, slot: PaletteSlot) {
        var cx = x
        for ch in text {
            guard let g = glyphs[ch] else { continue }
            for row in 0..<glyphHeight {
                for col in 0..<g.width where g.ink[row][col] {
                    grid[cx + col, y + row] = slot.rawValue
                }
            }
            cx += g.width + letterSpacing
        }
    }
}
