import CryptoKit
import XCTest
@testable import KPBRemote

final class RemoteProtocolTests: XCTestCase {
    func testScreenStatusKeepsLegacyCodesAndAddsDetailedFailure() {
        XCTAssertEqual(Wire.ScreenStatus.info.rawValue, 0)
        XCTAssertEqual(Wire.ScreenStatus.ended.rawValue, 1)
        XCTAssertEqual(Wire.ScreenStatus.detailFailed.rawValue, 2)
    }

    func testViewportPacketUsesBigEndianAndClampsCoordinates() {
        let packet = ViewportPacket.encode(ViewportPacket.pointer, [0.5, 1.5, -1])

        XCTAssertEqual(Array(packet), [ViewportPacket.pointer, 0x80, 0x00, 0xff, 0xff, 0x00, 0x00])
    }

    func testTouchTargetPacketPreservesTokenByteOrder() {
        XCTAssertEqual(Array(ViewportPacket.touchTargetPacket(0x01020304)), [ViewportPacket.touchTarget, 1, 2, 3, 4])
    }

    func testWireKeysAreDirectionSpecificAndDeterministic() {
        let secret = Data(repeating: 7, count: 16)
        let challenge = Data(repeating: 9, count: 16)

        let outgoing = Wire.key(secret: secret, challenge: challenge, direction: "c2s")
        let same = Wire.key(secret: secret, challenge: challenge, direction: "c2s")
        let incoming = Wire.key(secret: secret, challenge: challenge, direction: "s2c")

        XCTAssertEqual(outgoing.withUnsafeBytes { Data($0) }, same.withUnsafeBytes { Data($0) })
        XCTAssertNotEqual(outgoing.withUnsafeBytes { Data($0) }, incoming.withUnsafeBytes { Data($0) })
    }

    func testWireNonceContainsBigEndianCounter() throws {
        let nonce = try Wire.nonce(0x0102030405060708)

        XCTAssertEqual(Array(nonce.withUnsafeBytes { Data($0) }), [0, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8])
    }
}
