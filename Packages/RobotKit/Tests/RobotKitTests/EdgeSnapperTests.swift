import XCTest
@testable import RobotKit

final class EdgeSnapperTests: XCTestCase {
    // A 1440 x 875 visible area that starts above a 25pt Dock.
    let area = CGRect(x: 0, y: 25, width: 1440, height: 875)
    let size = CGSize(width: 72, height: 116)

    func rect(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }

    func testSnapsToFloorWithinThreshold() {
        let (r, edge) = EdgeSnapper.snap(rect(600, 25 + 39), in: area)
        XCTAssertEqual(edge, .floor)
        XCTAssertEqual(r.minY, 25)
        XCTAssertEqual(r.minX, 600)
    }

    func testStaysFreeOutsideThreshold() {
        let (r, edge) = EdgeSnapper.snap(rect(600, 25 + 41), in: area)
        XCTAssertEqual(edge, .free)
        XCTAssertEqual(r, rect(600, 66))
    }

    func testSnapsToLeftAndRight() {
        XCTAssertEqual(EdgeSnapper.snap(rect(30, 400), in: area).edge, .left)
        XCTAssertEqual(EdgeSnapper.snap(rect(30, 400), in: area).rect.minX, 0)

        let right = EdgeSnapper.snap(rect(1440 - 72 - 20, 400), in: area)
        XCTAssertEqual(right.edge, .right)
        XCTAssertEqual(right.rect.maxX, 1440)
    }

    func testCornerSnapsBothWaysAndCountsAsFloor() {
        let (r, edge) = EdgeSnapper.snap(rect(10, 40), in: area)
        XCTAssertEqual(edge, .floor)
        XCTAssertEqual(r.origin, CGPoint(x: 0, y: 25))
    }

    func testOffscreenGetsClampedBackOn() {
        let (r, _) = EdgeSnapper.snap(rect(-500, 2000), in: area)
        XCTAssertTrue(area.contains(r))
    }

    func testDraggedBelowTheDockLandsOnTheFloor() {
        let (r, edge) = EdgeSnapper.snap(rect(500, -30), in: area)
        XCTAssertEqual(edge, .floor)
        XCTAssertEqual(r.minY, 25)
    }

    func testDockingAreaLeavesPadding() {
        let docking = EdgeSnapper.dockingArea(for: area, padding: 12)
        let (r, edge) = EdgeSnapper.snap(rect(5, 30), in: docking)
        XCTAssertEqual(edge, .floor)
        XCTAssertEqual(r.minX, area.minX + 12)
        XCTAssertEqual(r.minY, area.minY + 12)
    }

    func testDockingAreaFallsBackWhenTooSmall() {
        let tiny = CGRect(x: 0, y: 0, width: 10, height: 10)
        XCTAssertEqual(EdgeSnapper.dockingArea(for: tiny, padding: 12), tiny)
    }

    func testPlacementRoundTrip() {
        let original = rect(300, 500)
        let p = Placement.from(content: original, in: area, edge: .free)
        let restored = p.rect(size: size, in: area)
        XCTAssertEqual(restored.minX, original.minX, accuracy: 0.001)
        XCTAssertEqual(restored.minY, original.minY, accuracy: 0.001)
    }

    func testPlacementSurvivesResolutionChange() {
        let p = Placement(fx: 1, fy: 0, edge: .floor)
        let bigger = CGRect(x: 0, y: 0, width: 2560, height: 1400)
        let r = p.rect(size: size, in: bigger)
        XCTAssertEqual(r.maxX, 2560)
        XCTAssertEqual(r.minY, 0)
    }

    func testPlacementReappliesEdge() {
        // Even if fy drifted, a floor robot goes back to the floor.
        let p = Placement(fx: 0.5, fy: 0.3, edge: .floor)
        XCTAssertEqual(p.rect(size: size, in: area).minY, area.minY)
        let right = Placement(fx: 0.2, fy: 0.5, edge: .right)
        XCTAssertEqual(right.rect(size: size, in: area).maxX, area.maxX)
    }
}
