import Foundation
import XCTest
@testable import KPBRemote

final class KeyPreviewStateTests: XCTestCase {
    func testShouldersUseIndependentSnapshotsAndKeepQuickPressesVisible() {
        var state = KeyPreviewState()
        state.setVisible(true)
        state.receiveSnapshot(Data())
        let subscription = state.subscription

        state.receiveSnapshot(Data([subscription, KPBKey.l2.rawValue, KPBKey.r2.rawValue]))
        XCTAssertEqual(state.held, [.l2, .r2])
        let flashes = state.pulses
        XCTAssertEqual(Set(flashes.keys), [.l2, .r2])

        // Switching the shared source clears the desktop control keys.
        state.reportLegacyHeld([])
        XCTAssertEqual(state.held, [.l2, .r2])
        state.receiveSnapshot(Data([subscription]))
        XCTAssertTrue(state.held.isEmpty)
        XCTAssertEqual(state.pulses, flashes)
    }

    func testLeavingPreviewAndDisconnectingClearKeysAndRejectStalePackets() {
        var state = KeyPreviewState()
        state.setVisible(true)
        state.receiveSnapshot(Data())
        let old = state.subscription
        state.receiveSnapshot(Data([old, KPBKey.l2.rawValue]))
        let reset = state.resetID

        state.setVisible(false)
        XCTAssertEqual(state.subscription, 0)
        XCTAssertTrue(state.held.isEmpty)
        XCTAssertTrue(state.pulses.isEmpty)
        XCTAssertNotEqual(state.resetID, reset)
        state.setVisible(true)
        let current = state.subscription
        XCTAssertNotEqual(current, old)
        state.receiveSnapshot(Data([old, KPBKey.r2.rawValue]))
        XCTAssertTrue(state.held.isEmpty)
        state.receiveSnapshot(Data([current, KPBKey.r2.rawValue]))
        XCTAssertEqual(state.held, [.r2])
        state.disconnect()
        XCTAssertTrue(state.held.isEmpty)
        XCTAssertTrue(state.pulses.isEmpty)
    }

    func testLegacyTapAndVoicePreviewRemainAvailable() {
        var state = KeyPreviewState()
        state.setVisible(true)
        state.reportLegacyTap(.l2)
        XCTAssertEqual(state.lastPress?.key, .l2)
        state.reportLegacyVoice(.r1)
        state.reportLegacyHeld([.a])
        XCTAssertEqual(state.held, [.r1, .a])
        state.reportLegacyVoice(nil)
        XCTAssertEqual(state.held, [.a])

        state.receiveSnapshot(Data())
        state.reportLegacyTap(.r2)
        XCTAssertTrue(state.held.isEmpty)
        XCTAssertTrue(state.pulses.isEmpty)
    }

    func testDuplicateAndInvalidSnapshotsDoNotReplayAKey() {
        var state = KeyPreviewState()
        state.setVisible(true)
        state.receiveSnapshot(Data())
        let id = state.subscription
        let report = Data([id, KPBKey.l2.rawValue])
        state.receiveSnapshot(report)
        let pressed = state
        state.receiveSnapshot(report)
        state.receiveSnapshot(Data([id, KPBKey.power.rawValue]))
        state.receiveSnapshot(Data([id, 255]))
        XCTAssertEqual(state, pressed)
    }
}
