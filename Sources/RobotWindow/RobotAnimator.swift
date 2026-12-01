import Foundation
import RobotKit

/// Decides which sprite frame to show right now.
///
/// Layers, highest priority first:
///   1. being dragged
///   2. a one-shot reaction (wave, celebrate, sassy) for its duration
///   3. the mode (focus, break, sleepy, worried)
///   4. motion from wandering (walking, sitting, standing) + looking at the cursor
///
/// Animations are driven by wall-clock time, not tick count, so lowering the
/// frame rate on battery doesn't slow the robot down; it just samples less often.
@MainActor
final class RobotAnimator {
    enum Mode: String, CaseIterable {
        case normal, focus, onBreak, sleepy, worried
    }

    enum Motion: Equatable {
        case standing
        case walking(dir: Int)
        case sitting
    }

    enum Reaction: String, CaseIterable {
        case wave, celebrate, celebrateBig, sassy

        var duration: TimeInterval {
            switch self {
            case .wave: return 1.6
            case .celebrate: return 1.2
            case .celebrateBig: return 2.6
            case .sassy: return 2.2
            }
        }
    }

    struct Gaze: Equatable {
        var x: Int
        var y: Int
    }

    var mode: Mode = .normal {
        didSet { if mode != oldValue { modeStartedAt = Date() } }
    }
    var motion: Motion = .standing
    var isDragged = false
    /// Where the cursor is, if it's close enough to look at.
    var gaze: Gaze?
    /// Glancing left/right while idly looking around.
    var idleLook: Int?
    /// Advanced by the controller each time the robot moves a pixel while walking.
    var walkStep = 0

    private var reaction: Reaction?
    private var reactionStartedAt = Date.distantPast
    private var modeStartedAt = Date()
    private var blinkPending = false
    private var nextBlinkAt = Date().addingTimeInterval(.random(in: 2...5))

    func play(_ r: Reaction) {
        reaction = r
        reactionStartedAt = Date()
    }

    func isReacting(at now: Date) -> Bool {
        guard let r = reaction else { return false }
        return now.timeIntervalSince(reactionStartedAt) < r.duration
    }

    /// Wandering only happens in normal mode with nothing else going on.
    func allowsWandering(at now: Date) -> Bool {
        mode == .normal && !isDragged && !isReacting(at: now)
    }

    /// Whether the current animation needs a higher frame rate to look smooth.
    func wantsFastFrames(at now: Date) -> Bool {
        // Walking moves at most ~9 sprite pixels a second, so the normal rate is plenty.
        isDragged || isReacting(at: now)
    }

    /// Makes the next frame a blink (used to acknowledge clicks).
    func blinkNow() {
        blinkPending = true
    }

    // MARK: Frame selection

    /// Call once per animation tick.
    func frame(at now: Date) -> SpriteFrames.Key {
        let t = now.timeIntervalSinceReferenceDate

        if isDragged {
            return .init(pose: .dangle(swing: Int(t / 0.22) % 2), eyes: .wide, mouth: .o)
        }

        if let r = reaction {
            let elapsed = now.timeIntervalSince(reactionStartedAt)
            if elapsed < r.duration { return reactionFrame(r, elapsed: elapsed, t: t) }
            reaction = nil
        }

        let look = gaze ?? Gaze(x: idleLook ?? 0, y: 0)
        let inMode = now.timeIntervalSince(modeStartedAt)

        switch mode {
        case .focus:
            // Sits still with headphones; the antenna light blinks while "working".
            return .init(pose: .stand(bob: 0), eyes: blink(now, .focused), mouth: .flat,
                         props: .init(headphones: true, antennaLit: Int(t / 0.6) % 2 == 0))
        case .onBreak:
            // Alternate a big stretch with sipping a juice box.
            if inMode.truncatingRemainder(dividingBy: 9) < 3 {
                return .init(pose: .armsUp(lift: 0), eyes: .happy, mouth: .grin)
            }
            return .init(pose: .stand(bob: Int(t / 0.8) % 2), eyes: blink(now, .open), mouth: .o,
                         lookX: look.x, props: .init(juiceBox: true))
        case .sleepy:
            return .init(pose: .sit(bob: Int(t / 1.4) % 2), eyes: .sleepy, mouth: .tiny,
                         props: .init(zzz: Int(t / 0.6) % 3))
        case .worried:
            return .init(pose: .stand(bob: Int(t / 0.4) % 2), eyes: blink(now, .wide), mouth: .frown,
                         lookX: look.x, props: .init(sweat: Int(t / 0.4) % 2))
        case .normal:
            break
        }

        switch motion {
        case .walking(let dir):
            return .init(pose: .walk(step: walkStep), eyes: blink(now, .open), mouth: .smile, lookX: dir)
        case .sitting:
            return .init(pose: .sit(bob: Int(t / 1.2) % 2), eyes: blink(now, .open), mouth: .smile,
                         lookX: look.x, lookY: look.y)
        case .standing:
            return .init(pose: .stand(bob: Int(t / 0.8) % 2), eyes: blink(now, .open), mouth: .smile,
                         lookX: look.x, lookY: look.y)
        }
    }

    private func reactionFrame(_ r: Reaction, elapsed e: TimeInterval, t: TimeInterval) -> SpriteFrames.Key {
        switch r {
        case .wave:
            return .init(pose: .wave(phase: Int(e / 0.25) % 2), eyes: .happy, mouth: .grin)
        case .celebrate, .celebrateBig:
            let lifts = [0, 3, 5, 3]
            let lift = lifts[Int(e / 0.1) % lifts.count]
            return .init(pose: .armsUp(lift: lift), eyes: .happy, mouth: .grin,
                         props: .init(sparkles: Int(e / 0.15) % 2, bigSparkles: r == .celebrateBig))
        case .sassy:
            // Eye roll first, then the side-eye.
            if e < 0.6 {
                return .init(pose: .stand(bob: 0), eyes: .open, mouth: .flat, lookY: -1)
            }
            return .init(pose: .stand(bob: Int(t / 0.8) % 2), eyes: .sassy, mouth: .smirk)
        }
    }

    /// A blink lasts exactly one tick, then the next one is scheduled.
    /// Sometimes it's a quick double blink.
    private func blink(_ now: Date, _ eyes: SpriteFrames.Eyes) -> SpriteFrames.Eyes {
        guard blinkPending || now >= nextBlinkAt else { return eyes }
        blinkPending = false
        let doubleBlink = Double.random(in: 0..<1) < 0.2
        nextBlinkAt = now.addingTimeInterval(doubleBlink ? 0.35 : .random(in: 2.5...6))
        return .blink
    }
}
