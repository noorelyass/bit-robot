// SpriteArt.swift
//
// The robot's pixel art. Edit freely: the shapes live here, the frame
// "recipes" that put the parts together live in SpriteFrames.swift.
//
// Legend (one character per pixel, see PaletteSlot):
//   .  transparent        O  outline         B  body
//   S  shade              H  highlight       F  face screen
//   E  eye / mouth        A  accent (lights, cheeks)
//   W  sparkle
//
// Rules: every row in a part must be the same width (a unit test checks).
// Right-side parts (right arm, right leg, right eye) are mirrored from the left ones.
// Coordinates in comments are on the robot's 32 x 32 grid (top-left = 0,0).

public enum SpriteArt {

    // MARK: Head

    /// 4 x 5 at (14, 1). Sits centered above the head.
    public static let antenna: [String] = [
        ".OO.",
        "OWAO",
        "OAAO",
        ".OO.",
        ".OO.",
    ]

    /// Antenna with the light off (blinks during focus mode).
    public static let antennaOff: [String] = [
        ".OO.",
        "OSSO",
        "OSSO",
        ".OO.",
        ".OO.",
    ]

    /// 18 x 14 at (7, 6). The face screen is the F area (10 x 6, starting at column 4, row 4).
    public static let head: [String] = [
        "..OOOOOOOOOOOOOO..",
        ".OHHHHHHHHHHHHBBO.",
        "OHHBBBBBBBBBBBBBSO",
        "OHBOOOOOOOOOOOOBSO",
        "OHBOFFFFFFFFFFOBSO",
        "OBBOFFFFFFFFFFOBSO",
        "OBBOFFFFFFFFFFOBSO",
        "OBBOFFFFFFFFFFOBSO",
        "OBBOFFFFFFFFFFOBSO",
        "OBBOFFFFFFFFFFOBSO",
        "OBBOOOOOOOOOOOOBSO",
        "OBBBBBBBBBBBBBBSSO",
        ".OSSSSSSSSSSSSSSO.",
        "..OOOOOOOOOOOOOO..",
    ]

    // MARK: Eyes
    // 3 x 3, drawn for the LEFT eye at screen column 1; the right eye is the mirror
    // image at screen column 6. Looking around shifts both boxes by a pixel.

    public static let eyeOpen: [String] = [
        "...",
        ".FE",
        ".EE",
    ]

    public static let eyeBlink: [String] = [
        "...",
        "...",
        ".EE",
    ]

    /// ^ ^
    public static let eyeHappy: [String] = [
        "...",
        ".E.",
        "E.E",
    ]

    public static let eyeWide: [String] = [
        ".EE",
        ".FE",
        ".EE",
    ]

    /// Droopy, for late nights.
    public static let eyeSleepy: [String] = [
        "...",
        "E..",
        ".EE",
    ]

    /// Flat lid + pupil to the side. NOT mirrored, so both eyes side-eye the same way.
    public static let eyeSassy: [String] = [
        "...",
        "EEE",
        "EE.",
    ]

    /// Lidded and determined, for focus mode.
    public static let eyeFocused: [String] = [
        "...",
        "EEE",
        ".EE",
    ]

    // MARK: Mouths
    // 10 x 2, drawn on screen rows 4-5. Includes the cheeks (A).

    public static let mouthSmile: [String] = [
        ".A.E..E.A.",
        "....EE....",
    ]

    public static let mouthGrin: [String] = [
        ".A.EEEE.A.",
        "...EAAE...",
    ]

    public static let mouthO: [String] = [
        ".A..EE..A.",
        "....EE....",
    ]

    public static let mouthFlat: [String] = [
        "..........",
        "...EEEE...",
    ]

    public static let mouthSmirk: [String] = [
        "........E.",
        "....EEEE..",
    ]

    public static let mouthFrown: [String] = [
        "....EE....",
        "...E..E...",
    ]

    public static let mouthTiny: [String] = [
        "..........",
        "....EE....",
    ]

    // MARK: Body and limbs

    /// 12 x 6 at (10, 20). Chest light is the 2 x 2 A block.
    public static let body: [String] = [
        ".OBBBBBBBBO.",
        "OBHHBBBBBBSO",
        "OBHBBAABBBSO",
        "OBBBBAABBBSO",
        "OBBBBBBBBBSO",
        ".OSSSSSSSSO.",
    ]

    /// 2 x 4 at (8, 21). Mirrored for the right arm at (22, 21).
    public static let armLeft: [String] = [
        "OO",
        "OB",
        "OB",
        "OO",
    ]

    /// 6 x 7 at (22, 15): right arm raised (wave frame A, cheering).
    /// Mirrored at (4, 15) for the left arm.
    public static let armRaised: [String] = [
        "...OO.",
        "..OBO.",
        "..OBO.",
        "..OBO.",
        ".OBO..",
        "OBO...",
        "OO....",
    ]

    /// 6 x 7 at (22, 15): wave frame B, hand tilted outward.
    public static let armRaisedOut: [String] = [
        "....OO",
        "...OBO",
        "...OBO",
        "..OBO.",
        ".OBO..",
        "OBO...",
        "OO....",
    ]

    /// 4 x 4 at (11, 26), standing. Mirrored for the right leg at (17, 26).
    public static let legLeft: [String] = [
        ".OBO",
        ".OBO",
        "OBBO",
        "OOOO",
    ]

    /// 3 x 5 at (12, 26), dangling while being dragged.
    public static let legDangle: [String] = [
        "OBO",
        "OBO",
        "OBO",
        "OBO",
        "OOO",
    ]

    /// 5 x 2 at (8, 28): a foot poking out while sitting. Mirrored at (19, 28).
    public static let sitFoot: [String] = [
        "OBBBO",
        "OOOOO",
    ]

    // MARK: Props

    /// 24 x 13 at (4, 3): over-ear headphones for focus mode.
    public static let headphones: [String] = [
        "..OOOOOOOOOOOOOOOOOOOO..",
        ".OAAAAAAAAAAAAAAAAAAAAO.",
        "OAO..................OAO",
        "OAO..................OAO",
        "OAO..................OAO",
        "OAO..................OAO",
        "OAO..................OAO",
        "OOOO................OOOO",
        "OAAO................OAAO",
        "OAAO................OAAO",
        "OAAO................OAAO",
        "OAAO................OAAO",
        "OOOO................OOOO",
    ]

    /// 4 x 6 at (24, 19): tiny juice box with a straw, for breaks.
    public static let juiceBox: [String] = [
        "..O.",
        "..O.",
        "OOOO",
        "OAAO",
        "OWAO",
        "OOOO",
    ]

    /// 3 x 4 beside the head when worried.
    public static let sweatDrop: [String] = [
        ".O.",
        "OHO",
        "OHO",
        ".O.",
    ]

    public static let zSmall: [String] = [
        "OOO",
        ".O.",
        "OOO",
    ]

    public static let zBig: [String] = [
        "OOOO",
        "..O.",
        ".O..",
        "OOOO",
    ]

    public static let sparkle: [String] = [
        ".W.",
        "WAW",
        ".W.",
    ]

    /// Every part, for validation in tests.
    public static let all: [(name: String, rows: [String])] = [
        ("antenna", antenna), ("antennaOff", antennaOff), ("head", head),
        ("eyeOpen", eyeOpen), ("eyeBlink", eyeBlink), ("eyeHappy", eyeHappy),
        ("eyeWide", eyeWide), ("eyeSleepy", eyeSleepy), ("eyeSassy", eyeSassy),
        ("eyeFocused", eyeFocused),
        ("mouthSmile", mouthSmile), ("mouthGrin", mouthGrin), ("mouthO", mouthO),
        ("mouthFlat", mouthFlat), ("mouthSmirk", mouthSmirk), ("mouthFrown", mouthFrown),
        ("mouthTiny", mouthTiny),
        ("body", body), ("armLeft", armLeft), ("armRaised", armRaised),
        ("armRaisedOut", armRaisedOut), ("legLeft", legLeft), ("legDangle", legDangle),
        ("sitFoot", sitFoot),
        ("headphones", headphones), ("juiceBox", juiceBox), ("sweatDrop", sweatDrop),
        ("zSmall", zSmall), ("zBig", zBig), ("sparkle", sparkle),
    ]
}
