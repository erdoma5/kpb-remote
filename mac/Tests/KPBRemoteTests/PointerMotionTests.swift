import XCTest
@testable import KPBRemote

final class PointerMotionTests: XCTestCase {
    func testFirstStepAndRepeatDelay() {
        var motion = PointerMotion()

        XCTAssertEqual(motion.distance(for: [.right], at: 0, zoom: 1), 1)
        XCTAssertNil(motion.distance(for: [.right], at: 0.05, zoom: 1))
        XCTAssertGreaterThan(motion.distance(for: [.right], at: 0.1, zoom: 1) ?? 0, 1)
    }

    func testDirectionChangeRestartsAcceleration() {
        var motion = PointerMotion()
        _ = motion.distance(for: [.right], at: 0, zoom: 1)
        _ = motion.distance(for: [.right], at: 0.3, zoom: 1)

        XCTAssertEqual(motion.distance(for: [.right, .up], at: 0.31, zoom: 1), 1)
        XCTAssertNil(motion.distance(for: [.right, .up], at: 0.32, zoom: 1))
    }

    func testZoomReducesHeldMovementSpeed() {
        var normal = PointerMotion()
        var zoomed = PointerMotion()
        _ = normal.distance(for: [.right], at: 0, zoom: 1)
        _ = zoomed.distance(for: [.right], at: 0, zoom: 4)

        let normalDistance = normal.distance(for: [.right], at: 0.1, zoom: 1)
        let zoomedDistance = zoomed.distance(for: [.right], at: 0.1, zoom: 4)

        XCTAssertGreaterThan(normalDistance ?? 0, zoomedDistance ?? 0)
    }

    func testEmptyDirectionsResetNextPress() {
        var motion = PointerMotion()
        _ = motion.distance(for: [.right], at: 0, zoom: 1)
        _ = motion.distance(for: [.right], at: 0.3, zoom: 1)

        XCTAssertNil(motion.distance(for: [], at: 0.31, zoom: 1))
        XCTAssertEqual(motion.distance(for: [.right], at: 0.32, zoom: 1), 1)
    }
}
