import CryptoKit
import XCTest
@testable import KPBRemote

final class RemoteProtocolTests: XCTestCase {
    func testScreenSessionTagKeepsCommandAndBigEndianIdentifier() {
        let tag = Wire.ScreenSessionTag(id: 0x8102_0304, type: Wire.screenOffer)
        let packet = Data([Wire.screenSession, 0x81, 2, 3, 4, Wire.screenOffer])
        XCTAssertEqual(Data([Wire.screenSession]) + tag.payload, packet)
        XCTAssertEqual(Wire.ScreenSessionTag(packet), tag)
        XCTAssertEqual(Wire.ScreenSessionTag(packet + Data([0x41])), tag)
        XCTAssertNil(Wire.ScreenSessionTag(packet.dropLast()))
        XCTAssertNil(Wire.ScreenSessionTag(Data([Wire.screenSession, 0, 0, 0, 0, Wire.screenOffer])))
    }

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
