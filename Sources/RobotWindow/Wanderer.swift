import Foundation
import CoreGraphics

/// The idle "life" loop while the robot lives on the floor: rest, wander to a
/// random spot, look around, sit for a while, repeat. Unhurried, with random pauses.
@MainActor
final class Wanderer {
    enum Step: Equatable {
        case stand(look: Int?)
        case sit
        case walk(dir: Int)
    }

    private enum Phase {
        case resting(until: Date)
        case looking(until: Date, nextFlip: Date, dir: Int)
        case sitting(until: Date)
        case walking(targetX: CGFloat)
    }

    // Give the user a moment after launch before wandering off.
    private var phase: Phase = .resting(until: Date().addingTimeInterval(.random(in: 8...15)))

    var isWalking: Bool {
        if case .walking = phase { return true }
        return false
    }

    /// Start wandering soon (debug menu).
    func walkSoon() {
        phase = .resting(until: Date())
    }

    /// - Parameters:
    ///   - x: the robot's current left edge (content, not window).
    ///   - width: the robot's content width.
    ///   - area: where it may walk (the padded visible frame).
    ///   - avoidX: cursor x if the cursor is low on the screen; walks won't cross it.
    ///   - stepSize: how far one walking step moves (one sprite pixel, in points).
    func update(now: Date, canWander: Bool, x: CGFloat, width: CGFloat,
                area: CGRect, avoidX: CGFloat?, stepSize: CGFloat) -> Step {
        switch phase {
        case .resting(let until):
            if canWander && now >= until {
                phase = chooseNext(now: now, x: x, width: width, area: area, avoidX: avoidX)
            }
            return .stand(look: nil)

        case .looking(let until, let nextFlip, let dir):
            if now >= until {
                phase = .resting(until: now.addingTimeInterval(.random(in: 3...8)))
                return .stand(look: nil)
            }
            if now >= nextFlip {
                let newDir = dir == 0 ? (Bool.random() ? -1 : 1) : (Bool.random() ? -dir : 0)
                phase = .looking(until: until, nextFlip: now.addingTimeInterval(.random(in: 0.7...1.4)), dir: newDir)
                return .stand(look: newDir)
            }
            return .stand(look: dir)

        case .sitting(let until):
            if now >= until {
                phase = .resting(until: now.addingTimeInterval(.random(in: 2...5)))
                return .stand(look: nil)
            }
            return .sit

        case .walking(let targetX):
            if !canWander {
                phase = .resting(until: now.addingTimeInterval(.random(in: 4...10)))
                return .stand(look: nil)
            }
            if abs(targetX - x) < stepSize {
                // Arrived. Pause, maybe look around or sit.
                let roll = Double.random(in: 0..<1)
                if roll < 0.5 {
                    phase = .resting(until: now.addingTimeInterval(.random(in: 4...14)))
                } else if roll < 0.75 {
                    phase = .looking(until: now.addingTimeInterval(.random(in: 3...5)),
                                     nextFlip: now.addingTimeInterval(0.5), dir: 0)
                } else {
                    phase = .sitting(until: now.addingTimeInterval(.random(in: 15...40)))
                }
                return .stand(look: nil)
            }
            return .walk(dir: targetX > x ? 1 : -1)
        }
    }

    private func chooseNext(now: Date, x: CGFloat, width: CGFloat, area: CGRect, avoidX: CGFloat?) -> Phase {
        let roll = Double.random(in: 0..<1)
        if roll < 0.25 {
            return .looking(until: now.addingTimeInterval(.random(in: 3...5)),
                            nextFlip: now.addingTimeInterval(0.4), dir: 0)
        }
        if roll < 0.4 {
            return .sitting(until: now.addingTimeInterval(.random(in: 15...40)))
        }

        // Walk somewhere, preferring a direction that has room and doesn't cross the cursor.
        let minX = area.minX, maxX = area.maxX - width
        let distance = CGFloat.random(in: 60...320)
        var options: [CGFloat] = [-1, 1].shuffled()
        options = options.filter { dir in
            let target = min(max(x + dir * distance, minX), maxX)
            guard abs(target - x) >= 30 else { return false }
            if let avoid = avoidX {
                let lo = min(x, target) - 60, hi = max(x, target) + width + 60
                if avoid > lo && avoid < hi { return false }
            }
            return true
        }
        guard let dir = options.first else {
            return .resting(until: now.addingTimeInterval(.random(in: 5...10)))
        }
        return .walking(targetX: min(max(x + dir * distance, minX), maxX))
    }
}
