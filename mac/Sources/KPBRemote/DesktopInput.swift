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
            guard let window, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
            let focusedWindow: AXUIElement? = attribute(app, kAXFocusedWindowAttribute)
            return matchesAccessibilityElement(window, focusedWindow)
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
        guard AXIsProcessTrusted(), let target = frontmostTarget(timeout: timeout), target.window != nil else { return nil }
        return target
    }

    struct ReturnTarget {
        let window: Target
        let element: AXUIElement

        func isCurrent() -> Bool {
            guard AXIsProcessTrusted(), window.isCurrent() else { return false }
            let current: AXUIElement? = attribute(window.app, kAXFocusedUIElementAttribute)
            return matchesAccessibilityElement(element, current)
        }
    }

    static func matchesAccessibilityElement(_ original: AXUIElement?, _ current: AXUIElement?) -> Bool {
        guard let original, let current else { return false }
        return CFEqual(original, current)
    }

    static func captureReturnFocus(timeout: Float = 0.25) -> ReturnTarget? {
        guard let window = captureReturnTarget(timeout: timeout),
              let element: AXUIElement = attribute(window.app, kAXFocusedUIElementAttribute) else { return nil }
        let target = ReturnTarget(window: window, element: element)
        return target.isCurrent() ? target : nil
    }

    static func captureTranscriptionProbe() -> (() -> String?)? {
        guard let focus = captureReturnFocus(timeout: 0.05) else { return nil }
        AXUIElementSetMessagingTimeout(focus.element, 0.05)
        guard let role: String = attribute(focus.element, kAXRoleAttribute),
              [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role),
              (attribute(focus.element, kAXSubroleAttribute) as String?) != kAXSecureTextFieldSubrole,
              let before: String = attribute(focus.element, kAXValueAttribute) else { return nil }
        var selection = CFRange(location: before.utf16.count, length: 0)
        if let raw: CFTypeRef = attribute(focus.element, kAXSelectedTextRangeAttribute),
           CFGetTypeID(raw) == AXValueGetTypeID() {
            guard AXValueGetValue(raw as! AXValue, .cfRange, &selection) else { return nil }
        }
        // With no caret information, only an append gives sufficient evidence.
        let range = NSRange(location: selection.location, length: selection.length)
        return {
            guard focus.isCurrent(), let after: String = attribute(focus.element, kAXValueAttribute) else { return nil }
            return insertedText(in: after, replacing: range, of: before)
        }
    }

    static func insertedText(in after: String, replacing range: NSRange, of before: String) -> String? {
        let original = before.utf16
        let updated = after.utf16
        guard range.location >= 0, range.length >= 0, range.location <= original.count,
              range.length <= original.count - range.location else { return nil }
        let prefix = original.prefix(range.location)
        let suffix = original.dropFirst(range.location + range.length)
        guard updated.count >= prefix.count + suffix.count, updated.starts(with: prefix),
              updated.suffix(suffix.count).elementsEqual(suffix) else { return nil }
        let added = updated.dropFirst(prefix.count).dropLast(suffix.count)
        guard !added.elementsEqual(original.dropFirst(range.location).prefix(range.length)) else { return nil }
        let text = String(decoding: added, as: UTF16.self)
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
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
