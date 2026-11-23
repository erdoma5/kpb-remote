import CoreGraphics
import Foundation

enum MouseDirection {
    case up, down, left, right
}

struct PointerMotion {
    private var directions: Set<MouseDirection> = []
    private var started: TimeInterval = 0
    private var lastStep: TimeInterval = 0

    mutating func distance(for keys: Set<MouseDirection>, at now: TimeInterval, zoom: CGFloat) -> CGFloat? {
        guard !keys.isEmpty else { reset(); return nil }
        if keys != directions {
            directions = keys
            started = now
            lastStep = now
            return 1
        }
        let elapsed = now - started
        let repeatDelay = 0.078
        guard elapsed >= repeatDelay else { return nil }
        let delta = min(MouseControl.stepInterval, now - lastStep)
        guard delta > 0 else { return nil }
        lastStep = now
        let ramp = CGFloat(min(1, (elapsed - repeatDelay) / 0.12))
        let startingSpeed = 275 / sqrt(zoom)
        let speed = startingSpeed + (480 - startingSpeed) * ramp
        return max(1, CGFloat(delta) * speed)
    }

    mutating func reset() { directions.removeAll() }
}

enum MouseControl {
    static let stepInterval = 1.0 / 60

    struct LeftDrag {
        private let release: CGEvent
        private let eventNumber: Int64
        fileprivate var position: CGPoint

        fileprivate init?(at point: CGPoint) {
            guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                     mouseCursorPosition: point, mouseButton: .left),
                  let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp,
                                   mouseCursorPosition: point, mouseButton: .left) else { return nil }
            eventNumber = down.getIntegerValueField(.mouseEventNumber)
            release = up
            position = point
            down.setIntegerValueField(.mouseEventClickState, value: 1)
            down.post(tap: .cghidEventTap)
        }

        fileprivate mutating func move(to point: CGPoint) -> Bool {
            guard let event = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged,
                                      mouseCursorPosition: point, mouseButton: .left) else { return false }
            event.setIntegerValueField(.mouseEventNumber, value: eventNumber)
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.post(tap: .cghidEventTap)
            position = point
            return true
        }

        func finish() {
            release.location = position
            release.timestamp = DispatchTime.now().uptimeNanoseconds
            release.setIntegerValueField(.mouseEventNumber, value: eventNumber)
            release.setIntegerValueField(.mouseEventClickState, value: 1)
            release.post(tap: .cghidEventTap)
        }
    }

    private static func directionVector(for directions: Set<MouseDirection>) -> CGVector {
        let x = CGFloat(directions.contains(.right) ? 1 : 0) - CGFloat(directions.contains(.left) ? 1 : 0)
        let y = CGFloat(directions.contains(.down) ? 1 : 0) - CGFloat(directions.contains(.up) ? 1 : 0)
        let length = hypot(x, y)
        return length > 0 ? CGVector(dx: x / length, dy: y / length) : .zero
    }

    static func move(_ directions: Set<MouseDirection>, distance: CGFloat, within bounds: CGRect?) -> Bool {
        guard let cursor = CGEvent(source: nil)?.location,
              let target = destination(from: cursor, directions, distance: distance, within: bounds) else { return false }
        return move(to: target)
    }

    static func drag(_ directions: Set<MouseDirection>, distance: CGFloat, within bounds: CGRect?,
                     active: inout LeftDrag?) -> Bool {
        guard let cursor = active?.position ?? CGEvent(source: nil)?.location,
              bounds?.contains(cursor) != false,
              let target = destination(from: cursor, directions, distance: distance, within: bounds) else { return false }
        if active == nil { active = LeftDrag(at: cursor) }
        return active?.move(to: target) ?? false
    }

    private static func destination(from cursor: CGPoint, _ directions: Set<MouseDirection>,
                                    distance: CGFloat, within bounds: CGRect?) -> CGPoint? {
        let direction = directionVector(for: directions)
        guard direction != .zero else { return nil }
        let start = bounds.map { constrain(cursor, to: $0) } ?? cursor
        let next = CGPoint(x: start.x + direction.dx * distance, y: start.y + direction.dy * distance)
        let target = bounds.map { constrain(next, to: $0) } ?? next
        return target != cursor ? target : nil
    }

    static func constrain(_ point: CGPoint, to bounds: CGRect) -> CGPoint {
        CGPoint(x: min(bounds.maxX - 1, max(bounds.minX, point.x)),
                y: min(bounds.maxY - 1, max(bounds.minY, point.y)))
    }

    static func move(to target: CGPoint) -> Bool {
        guard let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                  mouseCursorPosition: target, mouseButton: .left) else { return false }
        event.post(tap: .cghidEventTap)
        return true
    }

    static func scroll(_ directions: Set<MouseDirection>) {
        let direction = directionVector(for: directions)
        guard direction != .zero else { return }
        _ = scrollPixels(vertical: Int32((-direction.dy * 7).rounded()),
                         horizontal: Int32((-direction.dx * 7).rounded()))
    }

    static func scrollPixels(vertical: Int32, horizontal: Int32 = 0, at point: CGPoint? = nil) -> Bool {
        guard let cursor = point ?? CGEvent(source: nil)?.location,
              let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                  wheel1: vertical, wheel2: horizontal, wheel3: 0)
        else { return false }
        event.location = cursor
        event.post(tap: .cghidEventTap)
        return true
    }

    static func click(_ button: CGMouseButton, at point: CGPoint? = nil) -> Bool {
        let types: (CGEventType, CGEventType) = button == .right ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
        guard let cursor = point ?? CGEvent(source: nil)?.location,
              let down = CGEvent(mouseEventSource: nil, mouseType: types.0, mouseCursorPosition: cursor, mouseButton: button),
              let up = CGEvent(mouseEventSource: nil, mouseType: types.1, mouseCursorPosition: cursor, mouseButton: button)
        else { return false }
        if point != nil && !move(to: cursor) { return false }
        for event in [down, up] {
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.post(tap: .cghidEventTap)
        }
        return true
    }
}
