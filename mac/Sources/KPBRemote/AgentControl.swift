import AppKit
import ApplicationServices
import Carbon

enum AgentControl {
    private enum App: String {
        case codex = "com.openai.codex"
        case kimi = "com.kimi.code.desktop"
        case deepSeek = "com.deepseek.dsh"

        func isComposerRoot(_ node: AXUIElement) -> Bool {
            let tokens = classes(node)
            switch self {
            case .codex: return tokens.contains { $0.hasPrefix("ComposerLayoutBody") }
            case .kimi: return tokens.contains("composer-card")
            case .deepSeek: return tokens.contains { $0.hasSuffix("_composerSeat") }
            }
        }

        func isEditor(_ node: AXUIElement) -> Bool {
            guard DesktopInput.role(node) == kAXTextAreaRole else { return false }
            let tokens = classes(node)
            switch self {
            case .codex:
                return tokens.contains("ProseMirror") && labels(node).contains { $0.localizedCaseInsensitiveContains("Codex") }
            case .kimi:
                return tokens.contains("ProseMirror") && DesktopInput.ancestors(of: node).contains(where: isComposerRoot)
            case .deepSeek:
                return tokens.contains { $0.hasSuffix("_input") } && DesktopInput.ancestors(of: node).contains(where: isComposerRoot)
            }
        }

        func isSessionRow(_ node: AXUIElement) -> Bool {
            switch self {
            case .codex: return false
            case .kimi:
                return DesktopInput.role(node) == kAXGroupRole && classes(node).contains("se") &&
                    DesktopInput.ancestors(of: node).contains { classes($0).contains("side") }
            case .deepSeek:
                return DesktopInput.role(node) == kAXRowRole && classes(node).contains { $0.hasSuffix("_sessionRow") }
            }
        }

        func isSelectedSession(_ row: AXUIElement) -> Bool {
            switch self {
            case .codex: return false
            case .kimi: return classes(row).contains("on")
            case .deepSeek: return (DesktopInput.attribute(row, kAXSelectedAttribute) as Bool?) == true
            }
        }

        func transcriptScroller(for editor: AXUIElement) -> AXUIElement? {
            let parents = DesktopInput.ancestors(of: editor)
            switch self {
            case .codex: return parents.first { classes($0).contains("thread-scroll-container") }
            case .kimi:
                guard let chat = parents.first(where: { classes($0).contains("chat-main") }) else { return nil }
                return DesktopInput.descendants(chat).first { classes($0).contains("chat-scroll") }
            case .deepSeek: return parents.first { classes($0).contains { $0.hasSuffix("_scrollBody") } }
            }
        }
    }

    private static let approvalLabels: Set<String> = [
        "批准", "允许", "仅此一次", "仅本次", "允许一次", "仅此次允许", "仅允许本次", "允许本次", "允许此会话", "总是允许",
        "始终允许", "拒绝", "拒绝请求", "不允许", "允許", "拒絕", "Approve", "Approve request", "Approve once", "Allow",
        "Allow once", "Always allow", "Allow for this session", "Allow this session", "Decline", "Decline request", "Deny", "Reject"
    ]

    private struct WindowContext {
        let app: App
        let target: DesktopInput.Target
        let frame: CGRect
        let nodes: [AXUIElement]
        let composer: AXUIElement?
        let approvalOpen: Bool
        let popupOpen: Bool

        var isCurrent: Bool { target.isCurrent() }

        var sessions: [AXUIElement] {
            nodes.compactMap { node -> (AXUIElement, CGFloat)? in
                guard app.isSessionRow(node), let rect = DesktopInput.bounds(node), DesktopInput.visible(rect, in: frame) else { return nil }
                return (node, rect.minY)
            }.sorted { $0.1 < $1.1 }.map { $0.0 }
        }

        var transcript: CGRect? {
            guard let composer, let editorFrame = DesktopInput.bounds(composer), let scroller = app.transcriptScroller(for: composer),
                  let clip = DesktopInput.bounds(scroller)
            else { return nil }
            let usable = clip.intersection(frame)
            let top = usable.minY + (app == .codex ? 48 : 12)
            let height = min(editorFrame.minY - 24, usable.maxY) - top
            guard height >= 100 else { return nil }
            return CGRect(x: usable.minX, y: top, width: usable.width, height: height)
        }
    }

    static func composers(in nodes: [AXUIElement], bundleID: String?) -> [AXUIElement] {
        guard let bundleID, let profile = App(rawValue: bundleID) else { return [] }
        return nodes.filter(profile.isEditor)
    }

    static func isCodex(_ bundleID: String?) -> Bool { bundleID == App.codex.rawValue }
    static func isCodexEditor(_ node: AXUIElement) -> Bool { App.codex.isEditor(node) }

    struct CodexComposer {
        private let focus: DesktopInput.ReturnTarget
        private let root: AXUIElement
        private let windowTitle: String?

        fileprivate init(focus: DesktopInput.ReturnTarget, root: AXUIElement, window: AXUIElement) {
            self.focus = focus
            self.root = root
            windowTitle = DesktopInput.attribute(window, kAXTitleAttribute)
        }

        func matches(_ target: DesktopInput.Target, editor: AXUIElement) -> Bool {
            guard focus.target.pid == target.pid, let original = focus.target.window, let window = target.window else {
                return false
            }
            return CFEqual(original, window) && CFEqual(focus.focus, editor)
        }

        func draft() -> String? {
            guard AXIsProcessTrusted(), focus.isCurrent(), let window = focus.target.window,
                  (DesktopInput.attribute(window, kAXTitleAttribute) as String?) == windowTitle,
                  DesktopInput.ancestors(of: focus.focus).contains(where: { CFEqual($0, root) }),
                  let raw: String = DesktopInput.attribute(focus.focus, kAXValueAttribute) else { return nil }
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let placeholder: String? = DesktopInput.attribute(focus.focus, kAXPlaceholderValueAttribute)
            let knownPlaceholder = Set(["和Codex一起工作", "WorkwithCodex", "AskCodex"])
            return text == placeholder || knownPlaceholder.contains(text.filter { !$0.isWhitespace }) ? "" : text
        }

        func pressTab() -> Bool {
            draft() != nil && keyTap(kVK_Tab, pid: focus.target.pid)
        }
    }

    static func focusedCodexComposer() -> CodexComposer? {
        guard let target = DesktopInput.frontmostTarget(timeout: 0.08),
              target.bundleID == App.codex.rawValue,
              let editor: AXUIElement = DesktopInput.attribute(target.app, kAXFocusedUIElementAttribute) else { return nil }
        return codexComposer(in: target, editor: editor)
    }

    static func codexComposer(in target: DesktopInput.Target, editor: AXUIElement) -> CodexComposer? {
        guard target.bundleID == App.codex.rawValue, let window = target.window,
              App.codex.isEditor(editor), let root = DesktopInput.ancestors(of: editor).first(where: App.codex.isComposerRoot),
              let frame = DesktopInput.bounds(window), DesktopInput.isVisible(editor, in: frame) else { return nil }
        return CodexComposer(focus: DesktopInput.ReturnTarget(target: target, focus: editor), root: root, window: window)
    }

    static func navigate(_ action: RemoteAction) -> String {
        guard AXIsProcessTrusted() else { return "请授权 Mac 辅助功能" }
        guard let target = DesktopInput.frontmostTarget() else { return "无法识别前台应用" }
        guard let bundleID = target.bundleID, let app = App(rawValue: bundleID) else {
            return DesktopInput.navigate(action, in: target)
        }
        guard let context = context(for: app, in: target), context.isCurrent, context.composer != nil else {
            return "请先打开要操作的 Agent 对话"
        }
        guard !context.approvalOpen, !context.popupOpen else { return "请先关闭当前弹窗或处理审批" }
        switch action {
        case .previousChat, .nextChat:
            let previous = action == .previousChat
            if context.app == .codex {
                return DesktopInput.navigate(action, in: target)
            }
            let sessions = context.sessions
            guard let current = sessions.firstIndex(where: context.app.isSelectedSession) else { return "请先在侧栏选中会话" }
            let next = current + (previous ? -1 : 1)
            guard sessions.indices.contains(next), context.isCurrent else { return "侧栏没有相邻的可见会话" }
            return press(sessions[next]) ? action.title : "无法切换对话"
        case .agentPageUp, .agentPageDown:
            guard let viewport = context.transcript, context.isCurrent else { return "找不到当前对话的滚动区域" }
            let step = Int32(viewport.height * 0.88)
            let vertical = action == .agentPageUp ? step : -step
            let point = CGPoint(x: viewport.midX, y: viewport.midY)
            return MouseControl.scrollPixels(vertical: vertical, at: point) ? action.title : "无法滚动当前对话"
        default:
            return action.title
        }
    }

    private static func context(for profile: App, in target: DesktopInput.Target) -> WindowContext? {
        guard let window = target.window, let frame = DesktopInput.bounds(window) else { return nil }
        let nodes = DesktopInput.descendants(window)
        let editors = nodes.filter { profile.isEditor($0) && DesktopInput.isVisible($0, in: frame) }
        let focused: AXUIElement? = DesktopInput.attribute(target.app, kAXFocusedUIElementAttribute)
        let composer = editors.first { editor in
            if (DesktopInput.attribute(editor, kAXFocusedAttribute) as Bool?) == true { return true }
            return focused.map { CFEqual(editor, $0) } ?? false
        } ?? (editors.count == 1 ? editors.first : nil)
        let approvalRoles = [kAXButtonRole, kAXRadioButtonRole, kAXCheckBoxRole, kAXMenuItemRole]
        let hasApproval = nodes.contains {
            approvalRoles.contains(DesktopInput.role($0)) && !approvalLabels.isDisjoint(with: labels($0)) && DesktopInput.isVisible($0, in: frame)
        }
        let popupRoles = ["AXMenu", "AXListBox", "AXDialog", "AXSheet", "AXPopover"]
        let hasPopup = nodes.contains { node in
            guard node != window else { return false }
            let subrole: String = DesktopInput.attribute(node, kAXSubroleAttribute) ?? ""
            let nodeRole = DesktopInput.role(node)
            let expandedPicker = ["AXMenuButton", "AXPopUpButton", "AXComboBox"].contains(nodeRole) &&
                (DesktopInput.attribute(node, kAXExpandedAttribute) as Bool?) == true
            return (popupRoles.contains(nodeRole) || expandedPicker || subrole == "AXApplicationDialog" ||
                    subrole == "AXApplicationAlertDialog" || (DesktopInput.attribute(node, "AXModal") as Bool?) == true) &&
                DesktopInput.isVisible(node, in: frame)
        }
        return WindowContext(app: profile, target: target, frame: frame, nodes: nodes,
                             composer: composer, approvalOpen: hasApproval, popupOpen: hasPopup)
    }

    private static func labels(_ node: AXUIElement) -> Set<String> {
        Set([kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute].compactMap {
            (DesktopInput.attribute(node, $0) as String?)?.trimmingCharacters(in: .whitespacesAndNewlines)
        })
    }

    private static func classes(_ node: AXUIElement) -> [String] { DesktopInput.attribute(node, "AXDOMClassList") ?? [] }

    private static func press(_ node: AXUIElement) -> Bool {
        AXUIElementPerformAction(node, kAXPressAction as CFString) == .success
    }
}
