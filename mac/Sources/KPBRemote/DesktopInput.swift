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

    final class ReturnTarget {
        let target: Target
        let focus: AXUIElement
        private var focusChanged = false
        private var observer: AXObserver?
        private var activation: NSObjectProtocol?

        init(target: Target, focus: AXUIElement) {
            self.target = target
            self.focus = focus
            var listener: AXObserver?
            if AXObserverCreate(target.pid, { _, _, _, context in
                guard let context else { return }
                Unmanaged<ReturnTarget>.fromOpaque(context).takeUnretainedValue().focusChanged = true
            }, &listener) == .success, let listener {
                let context = Unmanaged.passUnretained(self).toOpaque()
                let notifications = [kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification]
                for name in notifications { AXObserverAddNotification(listener, target.app, name as CFString, context) }
                observer = listener
                CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(listener), .commonModes)
            }
            activation = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.processIdentifier != self.target.pid else { return }
                self.focusChanged = true
            }
        }

        deinit {
            if let observer {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            }
            if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        }

        func isCurrent() -> Bool {
            guard !focusChanged, target.isCurrent(),
                  let current: AXUIElement = attribute(target.app, kAXFocusedUIElementAttribute) else { return false }
            return CFEqual(focus, current)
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

    static func frontWindow(after previousPID: pid_t) -> (pid: pid_t, bounds: CGRect)? {
        guard let target = frontmostTarget(timeout: 0.05), target.pid != previousPID,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                  as? [[String: Any]] else { return nil }
        let frames = windows.compactMap { entry -> CGRect? in
            guard (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == target.pid,
                  (entry[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let raw = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: raw as CFDictionary),
                  frame.width >= 80, frame.height >= 60 else { return nil }
            return frame
        }
        // During a Space transition AX may already refer to a window that is still off-screen.
        if let window = target.window, let focused = bounds(window) {
            return frames.first(where: {
                abs($0.minX - focused.minX) <= 2 && abs($0.minY - focused.minY) <= 2 &&
                abs($0.width - focused.width) <= 2 && abs($0.height - focused.height) <= 2
            }).map { (target.pid, $0) }
        }
        return frames.first.map { (target.pid, $0) }
    }

    static func captureReturnTarget(timeout: Float = 0.25) -> ReturnTarget? {
        guard AXIsProcessTrusted(), let target = frontmostTarget(timeout: timeout),
              let focus: AXUIElement = attribute(target.app, kAXFocusedUIElementAttribute) else { return nil }
        return ReturnTarget(target: target, focus: focus)
    }

    static func returnKey(in target: ReturnTarget, shortcut: String) -> String {
        guard AXIsProcessTrusted() else { return "请授权 Mac 辅助功能" }
        guard target.isCurrent() else { return "输入焦点已变化，请重新按 \(shortcut)" }
        return keyTap(kVK_Return, pid: target.target.pid) ? "回车 ⏎" : "无法发送回车"
    }

    static func navigate(_ action: RemoteAction, in target: Target) -> String {
        let key: Int
        let flags: CGEventFlags
        switch action {
        case .previousChat: key = kVK_LeftArrow; flags = [.maskCommand, .maskAlternate]
        case .nextChat: key = kVK_RightArrow; flags = [.maskCommand, .maskAlternate]
        case .agentPageUp: key = kVK_PageUp; flags = []
        case .agentPageDown: key = kVK_PageDown; flags = []
        default: return action.title
        }
        guard target.isCurrent() else { return "前台窗口已变化" }
        return keyTap(key, flags: flags) ? action.title : "无法发送导航快捷键"
    }

    static func focusInput(preferCodexComposer: Bool = false, onFocus: ((Target, AXUIElement) -> Void)? = nil) -> String? {
        guard AXIsProcessTrusted() else { return "请授权 Mac 辅助功能" }
        guard let target = frontmostTarget(), let window = target.window, let frame = bounds(window) else { return nil }

        let prefersComposer = preferCodexComposer && AgentControl.isCodex(target.bundleID)
        let focused: AXUIElement? = attribute(target.app, kAXFocusedUIElementAttribute)
        if let focused, isEditable(focused), isVisible(focused, in: frame), target.isCurrent(),
           !prefersComposer || AgentControl.isCodexEditor(focused) {
            onFocus?(target, focused)
            return "输入框已聚焦"
        }
        let focusPath = focused.map { [$0] + ancestors(of: $0) } ?? []
        let popupRoles: Set<String> = ["AXDialog", "AXSheet", "AXPopover", "AXMenu", "AXListBox"]
        let scope = focusPath.prefix(while: { !CFEqual($0, window) })
            .first { node in
                let subrole: String? = attribute(node, kAXSubroleAttribute)
                return popupRoles.contains(role(node)) || subrole == "AXApplicationDialog" ||
                    subrole == "AXApplicationAlertDialog" || (attribute(node, "AXModal") as Bool?) == true
            } ?? window
        let nodes = descendants(scope)
        let composers = AgentControl.composers(in: nodes, bundleID: target.bundleID)
        let fields = nodes.filter { node in
            (isEditable(node) || composers.contains { CFEqual($0, node) }) && canFocus(node) && isVisible(node, in: frame)
        }
        let composerFields = prefersComposer ? fields.filter { field in composers.contains { CFEqual($0, field) } } : []
        let eligible = composerFields.isEmpty ? fields : composerFields
        guard let field = selectField(from: eligible, composers: composers, focusPath: focusPath), target.isCurrent()
        else { return nil }
        if (attribute(field, kAXFocusedAttribute) as Bool?) == true {
            onFocus?(target, field)
            return "输入框已聚焦"
        }
        guard AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else { return nil }
        onFocus?(target, field)
        return "已聚焦当前输入框"
    }

    private static func selectField(from fields: [AXUIElement], composers: [AXUIElement], focusPath: [AXUIElement]) -> AXUIElement? {
        if let current = fields.first(where: { field in focusPath.contains { CFEqual($0, field) } }) { return current }
        if fields.count == 1 { return fields[0] }
        if let pointer = CGEvent(source: nil)?.location {
            let beneathPointer = fields.filter { bounds($0)?.contains(pointer) == true }
            if beneathPointer.count == 1 { return beneathPointer[0] }
        }
        let preferred = fields.filter { field in composers.contains { CFEqual($0, field) } }
        if preferred.count == 1 { return preferred[0] }
        let textAreas = fields.filter { role($0) == kAXTextAreaRole }
        return textAreas.count == 1 ? textAreas[0] : nil
    }

    private static func isEditable(_ node: AXUIElement) -> Bool {
        let roles: Set<String> = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole]
        guard roles.contains(role(node)) else { return false }
        return (attribute(node, "AXEditable") as Bool?) ?? settable(node, kAXValueAttribute)
    }

    private static func canFocus(_ node: AXUIElement) -> Bool {
        (attribute(node, kAXEnabledAttribute) as Bool?) != false && settable(node, kAXFocusedAttribute)
    }

    private static func settable(_ node: AXUIElement, _ name: String) -> Bool {
        var flag: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(node, name as CFString, &flag) == .success && flag.boolValue
    }

    static func attribute<T>(_ node: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    static func role(_ node: AXUIElement) -> String { attribute(node, kAXRoleAttribute) ?? "" }

    static func ancestors(of node: AXUIElement) -> [AXUIElement] {
        var output: [AXUIElement] = []
        var current = node
        while output.count < 16, let parent: AXUIElement = attribute(current, kAXParentAttribute) {
            output.append(parent)
            current = parent
        }
        return output
    }

    static func descendants(_ root: AXUIElement) -> [AXUIElement] {
        let limit = 6000
        var nodes = [root]
        var index = 0
        while index < nodes.count && nodes.count < limit {
            let children: [AXUIElement] = attribute(nodes[index], kAXChildrenAttribute) ?? []
            nodes.append(contentsOf: children.prefix(limit - nodes.count))
            index += 1
        }
        return nodes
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

    static func isVisible(_ node: AXUIElement, in window: CGRect) -> Bool {
        guard let rect = bounds(node) else { return false }
        return visible(rect, in: window)
    }

    static func visible(_ rect: CGRect, in window: CGRect) -> Bool {
        rect.width >= 8 && rect.height >= 8 && window.intersects(rect)
    }
}
