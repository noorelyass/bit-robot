// SpriteFrames.swift
//
// Frame "recipes": where each part from SpriteArt goes for a given pose,
// expression and set of props.
//
// The robot is designed on a 32 x 32 grid. It's drawn at the bottom of a
// 32 x 40 canvas so the top 8 rows are headroom for jumps, z's and sparkles.
//
// Resting layout on the 32 x 32 grid:
//   antenna  x14..17  y1..5
//   head     x7..24   y6..19   (face screen x11..20, y10..15)
//   body     x10..21  y20..25
//   arms     x8..9 / x22..23   y21..24
//   legs     x11..14 / x17..20 y26..29

public enum SpriteFrames {
    public static let width = 32
    public static let height = 40
    /// Rows above the robot's 32 x 32 design.
    public static let headroom = 8

    public enum Eyes: Hashable, Sendable, CaseIterable {
        case open, blink, happy, wide, sleepy, sassy, focused
    }

    public enum Mouth: Hashable, Sendable, CaseIterable {
        case smile, grin, o, flat, smirk, frown, tiny
    }

    public enum Pose: Hashable, Sendable {
        /// bob 1 = head and arms sink a pixel (breathing).
        case stand(bob: Int)
        /// step 0-3: left foot up, both down, right foot up, both down.
        case walk(step: Int)
        case sit(bob: Int)
        /// While dragged. swing alternates which leg hangs lower.
        case dangle(swing: Int)
        /// Right arm up, phase alternates the hand.
        case wave(phase: Int)
        /// Both arms up; lift raises the whole robot (jumping). lift 0 = stretching.
        case armsUp(lift: Int)
    }

    public struct Props: Hashable, Sendable {
        public var headphones: Bool
        public var antennaLit: Bool
        public var juiceBox: Bool
        /// Sweat drop animation frame (nil = none).
        public var sweat: Int?
        /// Floating z's frame (nil = none).
        public var zzz: Int?
        /// Sparkle frame (nil = none).
        public var sparkles: Int?
        public var bigSparkles: Bool

        public init(headphones: Bool = false, antennaLit: Bool = true, juiceBox: Bool = false,
                    sweat: Int? = nil, zzz: Int? = nil, sparkles: Int? = nil, bigSparkles: Bool = false) {
            self.headphones = headphones
            self.antennaLit = antennaLit
            self.juiceBox = juiceBox
            self.sweat = sweat
            self.zzz = zzz
            self.sparkles = sparkles
            self.bigSparkles = bigSparkles
        }
    }

    public struct Key: Hashable, Sendable {
        public var pose: Pose
        public var eyes: Eyes
        public var mouth: Mouth
        /// -1, 0, 1: where the eyes look.
        public var lookX: Int
        public var lookY: Int
        public var props: Props

        public init(pose: Pose = .stand(bob: 0), eyes: Eyes = .open, mouth: Mouth = .smile,
                    lookX: Int = 0, lookY: Int = 0, props: Props = Props()) {
            self.pose = pose
            self.eyes = eyes
            self.mouth = mouth
            self.lookX = max(-1, min(1, lookX))
            self.lookY = max(-1, min(1, lookY))
            self.props = props
        }

        public static let resting = Key()
    }

    // MARK: Parts (parsed once)

    enum P {
        static let antenna = PixelGrid(SpriteArt.antenna)
        static let antennaOff = PixelGrid(SpriteArt.antennaOff)
        static let head = PixelGrid(SpriteArt.head)
        static let body = PixelGrid(SpriteArt.body)
        static let armLeft = PixelGrid(SpriteArt.armLeft)
        static let armRight = armLeft.mirrored()
        static let armRaised = PixelGrid(SpriteArt.armRaised)
        static let armRaisedOut = PixelGrid(SpriteArt.armRaisedOut)
        static let armRaisedLeft = armRaised.mirrored()
        static let legLeft = PixelGrid(SpriteArt.legLeft)
        static let legRight = legLeft.mirrored()
        static let legDangleLeft = PixelGrid(SpriteArt.legDangle)
        static let legDangleRight = legDangleLeft.mirrored()
        static let sitFootLeft = PixelGrid(SpriteArt.sitFoot)
        static let sitFootRight = sitFootLeft.mirrored()
        static let headphones = PixelGrid(SpriteArt.headphones)
        static let juiceBox = PixelGrid(SpriteArt.juiceBox)
        static let sweatDrop = PixelGrid(SpriteArt.sweatDrop)
        static let zSmall = PixelGrid(SpriteArt.zSmall)
        static let zBig = PixelGrid(SpriteArt.zBig)
        static let sparkle = PixelGrid(SpriteArt.sparkle)

        static let eyes: [Eyes: PixelGrid] = [
            .open: PixelGrid(SpriteArt.eyeOpen),
            .blink: PixelGrid(SpriteArt.eyeBlink),
            .happy: PixelGrid(SpriteArt.eyeHappy),
            .wide: PixelGrid(SpriteArt.eyeWide),
            .sleepy: PixelGrid(SpriteArt.eyeSleepy),
            .sassy: PixelGrid(SpriteArt.eyeSassy),
            .focused: PixelGrid(SpriteArt.eyeFocused),
        ]

        static let mouths: [Mouth: PixelGrid] = [
            .smile: PixelGrid(SpriteArt.mouthSmile),
            .grin: PixelGrid(SpriteArt.mouthGrin),
            .o: PixelGrid(SpriteArt.mouthO),
            .flat: PixelGrid(SpriteArt.mouthFlat),
            .smirk: PixelGrid(SpriteArt.mouthSmirk),
            .frown: PixelGrid(SpriteArt.mouthFrown),
            .tiny: PixelGrid(SpriteArt.mouthTiny),
        ]

        // Sparkle spots (robot grid coords; negative y uses the headroom).
        static let sparklesA = [(1, 4), (27, 9), (3, 16)]
        static let sparklesB = [(26, 1), (2, 10), (28, 17)]
        static let bigSparklesA = [(12, -6), (21, -4), (6, -1)]
        static let bigSparklesB = [(17, -7), (7, -4), (24, -2)]
    }

    /// Stamps parts with the robot's 32 x 32 coordinates, offset into the taller canvas.
    private struct Canvas {
        var grid = PixelGrid(width: SpriteFrames.width, height: SpriteFrames.height)
        var originY = SpriteFrames.headroom
        var clipped = 0
        mutating func put(_ part: PixelGrid, _ x: Int, _ y: Int) {
            clipped += grid.stamp(part, x: x, y: y + originY)
        }
    }

    /// Builds the canvas grid for a frame. Callers should cache the result.
    public static func compose(_ key: Key) -> PixelGrid { composeCounting(key).grid }

    /// Same as `compose`, plus how many pixels fell off the canvas (should always be 0).
    public static func composeCounting(_ key: Key) -> (grid: PixelGrid, clipped: Int) {
        var c = Canvas()
        var bodyDy = 0
        var bob = 0
        enum Arms { case down, wave(Int), bothUp }
        var arms = Arms.down

        func standingLegs() {
            c.put(P.legLeft, 11, 26)
            c.put(P.legRight, 17, 26)
        }

        // Legs first: everything above overlaps them.
        switch key.pose {
        case .stand(let b):
            bob = b
            standingLegs()
        case .walk(let step):
            let s = ((step % 4) + 4) % 4
            // A raised leg is drawn a pixel higher; its top hides behind the body.
            c.put(P.legLeft, 11, s == 0 ? 25 : 26)
            c.put(P.legRight, 17, s == 2 ? 25 : 26)
            bob = s % 2 // dips when both feet are down
        case .sit(let b):
            bodyDy = 3
            bob = b
            c.put(P.sitFootLeft, 8, 28)
            c.put(P.sitFootRight, 19, 28)
        case .dangle(let swing):
            let leftDrop = swing % 2 == 0 ? 0 : 1
            c.put(P.legDangleLeft, 12, 26 + leftDrop)
            c.put(P.legDangleRight, 17, 26 + (1 - leftDrop))
        case .wave(let phase):
            standingLegs()
            arms = .wave(phase)
        case .armsUp(let lift):
            c.originY -= lift
            standingLegs()
            arms = .bothUp
        }

        let headDy = bodyDy + bob

        c.put(P.body, 10, 20 + bodyDy)

        switch arms {
        case .down:
            c.put(P.armLeft, 8, 21 + headDy)
            c.put(P.armRight, 22, 21 + headDy)
        case .wave(let phase):
            c.put(P.armLeft, 8, 21 + headDy)
            c.put(phase % 2 == 0 ? P.armRaised : P.armRaisedOut, 22, 15 + bodyDy)
        case .bothUp:
            c.put(P.armRaisedLeft, 4, 15 + bodyDy)
            c.put(P.armRaised, 22, 15 + bodyDy)
        }

        // Head after arms and body, so a sinking head squashes the neck.
        c.put(P.head, 7, 6 + headDy)
        if key.props.headphones {
            c.put(P.headphones, 4, 3 + headDy)
        }
        c.put(key.props.antennaLit ? P.antenna : P.antennaOff, 14, 1 + headDy)

        // Face. Eyes are 3 x 3 boxes at screen columns 1 and 6, shifted by the gaze.
        let eye = P.eyes[key.eyes]!
        // Wide eyes use the top row of their box, so they can't look up without
        // drawing over the screen border.
        let lookY = key.eyes == .wide ? max(0, key.lookY) : key.lookY
        let eyeY = 10 + headDy + lookY
        c.put(eye, 12 + key.lookX, eyeY)
        c.put(key.eyes == .sassy ? eye : eye.mirrored(), 17 + key.lookX, eyeY)
        c.put(P.mouths[key.mouth]!, 11, 14 + headDy)

        // Props
        if key.props.juiceBox {
            c.put(P.juiceBox, 24, 19 + bodyDy)
        }
        if let s = key.props.sweat {
            c.put(P.sweatDrop, 25, 7 + headDy + (s % 2))
        }
        // Floating effects belong to the scene, not the robot: they don't jump with it.
        c.originY = headroom
        if let z = key.props.zzz {
            let p = z % 3
            c.put(P.zSmall, 25, 3 + headDy - p)
            c.put(P.zBig, 28, -2 + headDy - p)
        }
        if let s = key.props.sparkles {
            let even = s % 2 == 0
            for (x, y) in even ? P.sparklesA : P.sparklesB { c.put(P.sparkle, x, y) }
            if key.props.bigSparkles {
                for (x, y) in even ? P.bigSparklesA : P.bigSparklesB { c.put(P.sparkle, x, y) }
            }
        }
        return (c.grid, c.clipped)
    }

    /// The robot's footprint in the resting pose, in canvas coordinates. Used for
    /// edge snapping so the feet (not the transparent margin) touch the floor.
    public static let restingBounds: PixelGrid.Bounds = compose(.resting).opaqueBounds
        ?? PixelGrid.Bounds(minX: 0, minY: 0, maxX: width - 1, maxY: height - 1)
}
