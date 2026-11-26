import AppKit
import ApplicationServices
import Carbon

enum DesktopInput {
    struct Target {
        let pid: pid_t
        let bundleID: String?
        let app: AXUIElement
        let window: AXUIElement?

        func isCurrent() -> Bool {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
            let focusedWindow: AXUIElement? = attribute(app, kAXFocusedWindowAttribute)
            switch (window, focusedWindow) {
            case let (original?, current?): return CFEqual(original, current)
            case (nil, nil): return true
            default: return false
            }
        }
    }

    static func frontmostTarget(timeout: Float = 0.25) -> Target? {
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, timeout)
        return Target(pid: front.processIdentifier, bundleID: front.bundleIdentifier, app: app,
                      window: attribute(app, kAXFocusedWindowAttribute))
    }

    static func matchesSharedWindow(_ id: CGWindowID, target: Target) -> Bool {
        guard let window = target.window, let focusedBounds = bounds(window),
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]],
              let front = windows.first(where: { entry in
                  guard (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == target.pid,
                        (entry[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                        let rawBounds = entry[kCGWindowBounds as String] as? NSDictionary,
                        let bounds = CGRect(dictionaryRepresentation: rawBounds as CFDictionary) else { return false }
                  // Small tooltips can be ahead of the document window in the Window Server list.
                  return abs(focusedBounds.minX - bounds.minX) <= 2 && abs(focusedBounds.minY - bounds.minY) <= 2 &&
                      abs(focusedBounds.width - bounds.width) <= 2 && abs(focusedBounds.height - bounds.height) <= 2
              }) else { return false }
        return (front[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id && target.isCurrent()
    }

    static func captureReturnTarget(timeout: Float = 0.25) -> Target? {
        guard AXIsProcessTrusted() else { return nil }
        return frontmostTarget(timeout: timeout)
    }

    struct ReturnTarget {
        let window: Target
        let element: AXUIElement?

        func isCurrent() -> Bool {
            guard window.isCurrent() else { return false }
            let current: AXUIElement? = attribute(window.app, kAXFocusedUIElementAttribute)
            switch (element, current) {
            case let (original?, focused?): return CFEqual(original, focused)
            case (nil, nil): return true
            default: return false
            }
        }
    }

    static func captureReturnFocus() -> ReturnTarget? {
        guard let window = captureReturnTarget() else { return nil }
        return ReturnTarget(window: window, element: attribute(window.app, kAXFocusedUIElementAttribute))
    }

    static func attribute<T>(_ node: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    static func bounds(_ node: AXUIElement) -> CGRect? {
        guard let rawPoint: CFTypeRef = attribute(node, kAXPositionAttribute), CFGetTypeID(rawPoint) == AXValueGetTypeID(),
              let rawSize: CFTypeRef = attribute(node, kAXSizeAttribute), CFGetTypeID(rawSize) == AXValueGetTypeID()
        else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(rawPoint as! AXValue, .cgPoint, &point),
              AXValueGetValue(rawSize as! AXValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: point, size: size)
    }


}
