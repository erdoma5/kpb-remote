import CoreGraphics
import Foundation
import ScreenCaptureKit

enum ViewportPacket {
    static let reset: UInt8 = 1
    static let content: UInt8 = 2
    static let pointer: UInt8 = 3
    static let hidden: UInt8 = 4
    static let touchTarget: UInt8 = 5
    static let switching: UInt8 = 6
    static let sourceInfo: UInt8 = 7

    static func touchTargetPacket(_ token: UInt32) -> Data {
        var networkToken = token.bigEndian
        return Data([touchTarget]) + withUnsafeBytes(of: &networkToken) { Data($0) }
    }

    static func encode(_ kind: UInt8, _ values: [CGFloat]) -> Data {
        var packet = Data([kind])
        for value in values {
            let number = UInt16((min(1, max(0, value)) * CGFloat(UInt16.max)).rounded())
            packet.append(UInt8(truncatingIfNeeded: number >> 8))
            packet.append(UInt8(truncatingIfNeeded: number))
        }
        return packet
    }
}

struct ViewportGeometry {
    let screenBounds: CGRect
    private let frameContent: CGRect
    let contentPacket: Data

    init?(info: [SCStreamFrameInfo: Any], videoWidth: Int, videoHeight: Int, fallback: CGRect) {
        guard videoWidth > 0, videoHeight > 0 else { return nil }
        let screen = Self.rect(info[.screenRect]) ?? fallback
        guard Self.valid(screen) else { return nil }
        screenBounds = screen

        // ScreenCaptureKit describes the captured content in points. Convert its placement to the encoded frame.
        let scale = CGFloat((info[.scaleFactor] as? NSNumber)?.doubleValue ?? 1)
        guard scale.isFinite && scale > 0,
              let content = Self.rect(info[.contentRect]), Self.valid(content)
        else { return nil }
        let fx = scale / CGFloat(videoWidth), fy = scale / CGFloat(videoHeight)
        let unitFrame = CGRect(x: 0, y: 0, width: 1, height: 1)
        let bounds = CGRect(x: content.minX * fx, y: content.minY * fy,
                            width: content.width * fx, height: content.height * fy).intersection(unitFrame)
        guard Self.valid(bounds) else { return nil }
        frameContent = bounds
        contentPacket = ViewportPacket.encode(ViewportPacket.content, [bounds.minX, bounds.minY, bounds.maxX, bounds.maxY])
    }

    func pointerPacket(at position: CGPoint) -> Data? {
        guard position.x.isFinite, position.y.isFinite, screenBounds.contains(position) else { return nil }
        let x = (position.x - screenBounds.minX) / screenBounds.width
        let y = (position.y - screenBounds.minY) / screenBounds.height
        return ViewportPacket.encode(ViewportPacket.pointer,
                                     [frameContent.minX + x * frameContent.width, frameContent.minY + y * frameContent.height])
    }

    func hasSameTouchLayout(as geometry: ViewportGeometry) -> Bool {
        contentPacket == geometry.contentPacket && screenBounds == geometry.screenBounds
    }

    func touchPosition(x: UInt16, y: UInt16) -> CGPoint {
        let fractionX = CGFloat(x) / CGFloat(UInt16.max)
        let fractionY = CGFloat(y) / CGFloat(UInt16.max)
        return CGPoint(x: min(screenBounds.maxX.nextDown, screenBounds.minX + screenBounds.width * fractionX),
                       y: min(screenBounds.maxY.nextDown, screenBounds.minY + screenBounds.height * fractionY))
    }

    private static func rect(_ raw: Any?) -> CGRect? {
        if let value = raw as? NSValue { return value.rectValue }
        if let dictionary = raw as? NSDictionary { return CGRect(dictionaryRepresentation: dictionary as CFDictionary) }
        return nil
    }

    private static func valid(_ rect: CGRect) -> Bool {
        !rect.isEmpty && rect.minX.isFinite && rect.minY.isFinite && rect.maxX.isFinite && rect.maxY.isFinite
    }
}
