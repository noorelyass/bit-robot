import AppKit
import RobotKit

/// Remembers where the robot sits on each display.
@MainActor
final class PositionStore {
    private struct Stored: Codable {
        /// The display you last put the robot on. If it's unplugged the robot
        /// moves to another screen, and comes back when it's reconnected.
        var preferredDisplay: String?
        var placements: [String: Placement] = [:]
    }

    private let key = "robot.positions.v1"
    private var stored: Stored

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode(Stored.self, from: data) {
            stored = decoded
        } else {
            stored = Stored()
        }
    }

    var preferredDisplay: String? { stored.preferredDisplay }

    func placement(for display: String) -> Placement? { stored.placements[display] }

    func save(_ placement: Placement, for display: String) {
        stored.placements[display] = placement
        stored.preferredDisplay = display
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    /// Stable identifier across reboots and reconnects (CGDirectDisplayID isn't).
    var displayKey: String {
        guard let id = displayID else { return localizedName }
        if let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
           let string = CFUUIDCreateString(nil, uuid) {
            return string as String
        }
        return "display-\(id)"
    }
}
