import CoreGraphics

/// Where the robot lives on a screen. Only `.floor` robots wander (Phase 2).
public enum DockEdge: String, Codable, Sendable {
    case floor, left, right, free
}

/// Pure geometry for keeping the robot on screen and snapping it to edges.
/// All rects are in AppKit screen coordinates (origin bottom-left, y up).
public enum EdgeSnapper {
    public static let defaultThreshold: CGFloat = 40

    /// Breathing room between the robot and the screen edges, in points.
    public static let defaultPadding: CGFloat = 12

    /// The area the robot may occupy: the screen's visible frame shrunk by `padding`
    /// on every side. Snapping and saved positions both work inside this area,
    /// so "on the floor" means `padding` points above the real bottom edge.
    public static func dockingArea(for visibleFrame: CGRect, padding: CGFloat = defaultPadding) -> CGRect {
        let padded = visibleFrame.insetBy(dx: padding, dy: padding)
        return padded.isEmpty ? visibleFrame : padded
    }

    /// Moves `rect` the minimum amount so it sits fully inside `area`.
    public static func clamp(_ rect: CGRect, into area: CGRect) -> CGRect {
        var r = rect
        if r.width >= area.width {
            r.origin.x = area.minX
        } else {
            r.origin.x = min(max(r.minX, area.minX), area.maxX - r.width)
        }
        if r.height >= area.height {
            r.origin.y = area.minY
        } else {
            r.origin.y = min(max(r.minY, area.minY), area.maxY - r.height)
        }
        return r
    }

    /// Clamps on screen, then snaps to the floor and/or a side edge if within `threshold`.
    /// In a bottom corner the robot snaps to both, and counts as living on the floor.
    public static func snap(_ content: CGRect, in area: CGRect,
                            threshold: CGFloat = defaultThreshold) -> (rect: CGRect, edge: DockEdge) {
        var r = clamp(content, into: area)
        var edge = DockEdge.free

        let toLeft = r.minX - area.minX
        let toRight = area.maxX - r.maxX
        let toFloor = r.minY - area.minY

        if toLeft <= threshold && toLeft <= toRight {
            r.origin.x = area.minX
            edge = .left
        } else if toRight <= threshold {
            r.origin.x = area.maxX - r.width
            edge = .right
        }
        if toFloor <= threshold {
            r.origin.y = area.minY
            edge = .floor
        }
        return (r, edge)
    }
}

/// A position saved relative to a screen's visible area, so it survives
/// resolution changes and Dock moves.
public struct Placement: Codable, Equatable, Sendable {
    /// 0 = left edge, 1 = right edge (of the space the robot can occupy).
    public var fx: Double
    /// 0 = floor, 1 = top.
    public var fy: Double
    public var edge: DockEdge

    public init(fx: Double, fy: Double, edge: DockEdge) {
        self.fx = fx
        self.fy = fy
        self.edge = edge
    }

    /// First-launch spot: on the floor, toward the right.
    public static let `default` = Placement(fx: 0.85, fy: 0, edge: .floor)

    public static func from(content: CGRect, in area: CGRect, edge: DockEdge) -> Placement {
        func fraction(_ offset: CGFloat, _ room: CGFloat) -> Double {
            guard room > 0 else { return 0 }
            return min(max(Double(offset / room), 0), 1)
        }
        return Placement(
            fx: fraction(content.minX - area.minX, area.width - content.width),
            fy: fraction(content.minY - area.minY, area.height - content.height),
            edge: edge
        )
    }

    /// Turns the saved placement back into a rect of `size` inside `area`,
    /// re-applying the edge exactly so a floor robot is always on the floor.
    public func rect(size: CGSize, in area: CGRect) -> CGRect {
        var r = CGRect(
            x: area.minX + CGFloat(fx) * max(area.width - size.width, 0),
            y: area.minY + CGFloat(fy) * max(area.height - size.height, 0),
            width: size.width, height: size.height
        )
        switch edge {
        case .floor: r.origin.y = area.minY
        case .left: r.origin.x = area.minX
        case .right: r.origin.x = area.maxX - size.width
        case .free: break
        }
        return EdgeSnapper.clamp(r, into: area)
    }
}
