import AppKit
import ApplicationServices
import Carbon
import Foundation

enum KPBKey: UInt8, CaseIterable, Identifiable, Codable {
    case up = 1, down, left, right, a, b, x, y, l1, r1, l2, r2
    case start, select, aya, custom1, custom2, equal, volumeDown, volumeUp, power

    var id: UInt8 { rawValue }

    var systemReserved: Bool { [.aya, .volumeDown, .volumeUp, .power].contains(self) }

    var dpadDirection: MouseDirection? {
        switch self {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .up: return "↑"
        case .down: return "↓"
        case .left: return "←"
        case .right: return "→"
        case .a, .b, .x, .y, .l1, .r1, .l2, .r2, .start, .select, .aya:
            return String(describing: self).uppercased()
        case .custom1: return "自定义 1"
        case .custom2: return "自定义 2"
        case .equal: return "="
        case .volumeDown: return "音量−"
        case .volumeUp: return "音量＋"
        case .power: return "电源"
        }
    }
}

struct KeyPreviewPulse {
    let key: KPBKey
    let id = UUID()
}

struct KeyRepeatTarget: Equatable {
    let key: KPBKey
    let modifier: KPBKey?

    func isHeld(in keys: Set<KPBKey>) -> Bool {
        keys.contains(key) && (modifier.map { keys.contains($0) } ?? true)
    }

    func includes(_ key: KPBKey) -> Bool {
        key == self.key || key == modifier
    }
}

enum RemoteAction: String, CaseIterable, Identifiable, Codable {
    case none, voice, up, down, left, right, pageUp, pageDown, home, end, escape, copy, paste
    case backspace, forwardDelete, undo, redo, tab
    case mouseUp, mouseDown, mouseLeft, mouseRight, mouseLeftClick, mouseRightClick
    case previousDisplay, nextDisplay, modifier, keyGuide, streamControls
    case returnKey, missionControl

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "未分配"
        case .voice: return "按住说话"
        case .up: return "方向键 ↑"
        case .down: return "方向键 ↓"
        case .left: return "方向键 ←"
        case .right: return "方向键 →"
        case .pageUp: return "向上翻页"
        case .pageDown: return "向下翻页"
        case .home: return "Home"
        case .end: return "End"
        case .escape: return "Esc"
        case .backspace: return "退格 ⌫"
        case .forwardDelete: return "向前删除 ⌦"
        case .undo: return "撤销 ⌘Z"
        case .redo: return "重做 ⌘⇧Z"
        case .tab: return "Tab ⇥"
        case .copy: return "复制 ⌘C"
        case .paste: return "粘贴 ⌘V"
        case .mouseUp: return "鼠标向上移动 ↑"
        case .mouseDown: return "鼠标向下移动 ↓"
        case .mouseLeft: return "鼠标向左移动 ←"
        case .mouseRight: return "鼠标向右移动 →"
        case .mouseLeftClick: return "鼠标左键点击"
        case .mouseRightClick: return "鼠标右键点击"
        case .previousDisplay: return "上一块显示器"
        case .nextDisplay: return "下一块显示器"
        case .modifier: return "按住使用组合键"
        case .keyGuide: return "显示掌机键位提示"
        case .streamControls: return "显示远程桌面菜单"
        case .returnKey: return "回车 ⏎"
        case .missionControl: return "窗口总览（调度中心）"
        }
    }

    var mouseDirection: MouseDirection? {
        switch self {
        case .mouseUp: return .up
        case .mouseDown: return .down
        case .mouseLeft: return .left
        case .mouseRight: return .right
        default: return nil
        }
    }

    var feedbackTitle: String {
        switch self {
        case .copy: "复制"
        case .paste: "粘贴"
        case .backspace: "删除"
        case .forwardDelete: "向前删除"
        case .undo: "撤销"
        case .redo: "重做"
        case .tab: "Tab"
        case .returnKey: "回车"
        case .mouseLeftClick: "左键点击"
        case .mouseRightClick: "右键点击"
        case .previousDisplay: "上一屏"
        case .nextDisplay: "下一屏"
        case .missionControl: "窗口总览"
        default: title
        }
    }

    var isMouseAction: Bool { mouseDirection != nil || self == .mouseLeftClick || self == .mouseRightClick }

    var keyboardShortcut: KeyboardShortcut? {
        switch self {
        case .up: KeyboardShortcut(keyCode: kVK_UpArrow)
        case .down: KeyboardShortcut(keyCode: kVK_DownArrow)
        case .left: KeyboardShortcut(keyCode: kVK_LeftArrow)
        case .right: KeyboardShortcut(keyCode: kVK_RightArrow)
        case .pageUp: KeyboardShortcut(keyCode: kVK_PageUp)
        case .pageDown: KeyboardShortcut(keyCode: kVK_PageDown)
        case .home: KeyboardShortcut(keyCode: kVK_Home)
        case .end: KeyboardShortcut(keyCode: kVK_End)
        case .escape: KeyboardShortcut(keyCode: kVK_Escape)
        case .backspace: KeyboardShortcut(keyCode: kVK_Delete)
        case .forwardDelete: KeyboardShortcut(keyCode: kVK_ForwardDelete)
        case .undo: KeyboardShortcut(keyCode: kVK_ANSI_Z, command: true)
        case .redo: KeyboardShortcut(keyCode: kVK_ANSI_Z, command: true, shift: true)
        case .tab: KeyboardShortcut(keyCode: kVK_Tab)
        case .copy: KeyboardShortcut(keyCode: kVK_ANSI_C, command: true)
        case .paste: KeyboardShortcut(keyCode: kVK_ANSI_V, command: true)
        case .returnKey: .returnKey
        default: nil
        }
    }

    func perform() -> String {
        if let shortcut = keyboardShortcut {
            let result = shortcut.perform()
            return result == shortcut.title ? title : result
        }
        switch self {
        case .mouseLeftClick, .mouseRightClick:
            guard AXIsProcessTrusted() else { return "请授权 Mac 辅助功能" }
            return MouseControl.click(self == .mouseRightClick ? .right : .left) ? title : "无法点击鼠标"
        case .mouseUp, .mouseDown, .mouseLeft, .mouseRight: return "按住移动鼠标需要新版 KPB App"
        default: return title
        }
    }
}

struct KPBChord: Identifiable, Codable, Equatable {
    let modifier: KPBKey
    let key: KPBKey
    let action: RemoteAction
    let shortcut: KeyboardShortcut?

    init(modifier: KPBKey, key: KPBKey, action: RemoteAction = .none, shortcut: KeyboardShortcut? = nil) {
        self.modifier = modifier
        self.key = key
        self.action = action
        self.shortcut = shortcut
    }

    var id: String { "\(modifier.rawValue)-\(key.rawValue)" }
    var title: String { "\(modifier.title) + \(key.title)" }
    var actionTitle: String { shortcut?.title ?? action.title }

    static let modifierKeys: [KPBKey] = [.select, .start]
    static let actionKeys: [KPBKey] = [.a, .b, .x, .y, .up, .down, .left, .right, .start, .l1, .r1, .l2, .r2]

    static func actionKeys(for modifier: KPBKey) -> [KPBKey] {
        actionKeys.filter { $0 != modifier }
    }

    static func resolved(custom: [KPBChord], disabledIDs: Set<String> = [], removedIDs: Set<String> = []) -> [KPBChord] {
        let overrides = Dictionary(custom.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        let layoutIDs = Set(layout.map(\.id))
        return (layout.map { overrides[$0.id] ?? $0 } + custom.filter { !layoutIDs.contains($0.id) })
            .filter { !disabledIDs.contains($0.id) && !removedIDs.contains($0.id) }
    }

    static func upsert(_ chord: KPBChord, replacing originalID: String? = nil, custom: inout [KPBChord],
                       disabledIDs: inout Set<String>, removedIDs: inout Set<String>) {
        if let originalID, originalID != chord.id {
            custom.removeAll { $0.id == originalID }
            removedIDs.insert(originalID)
            disabledIDs.remove(originalID)
        }
        custom.removeAll { $0.id == chord.id }
        custom.append(chord)
        removedIDs.remove(chord.id)
        if originalID != chord.id { disabledIDs.remove(chord.id) }
    }

    static let layout: [KPBChord] = [
        .init(modifier: .select, key: .a, action: .returnKey),
        .init(modifier: .select, key: .b, shortcut: .selectAll),
        .init(modifier: .select, key: .x, action: .redo),
        .init(modifier: .select, key: .y, action: .forwardDelete),
        .init(modifier: .select, key: .up, action: .pageUp),
        .init(modifier: .select, key: .down, action: .pageDown),
        .init(modifier: .select, key: .left, action: .home),
        .init(modifier: .select, key: .right, action: .end),
        .init(modifier: .select, key: .start, action: .missionControl),
        .init(modifier: .start, key: .left, action: .left),
        .init(modifier: .start, key: .right, action: .right),
        .init(modifier: .start, key: .up, action: .up),
        .init(modifier: .start, key: .down, action: .down)
    ]

    static let recommended: [KPBKey: RemoteAction] = [
        .up: .mouseUp, .down: .mouseDown, .left: .mouseLeft, .right: .mouseRight,
        .a: .mouseLeftClick, .b: .escape, .x: .undo, .y: .backspace,
        .l1: .tab, .l2: .previousDisplay, .r2: .nextDisplay,
        .select: .modifier, .start: .none, .custom1: .streamControls, .custom2: .keyGuide
    ]
}

func keyTap(_ code: Int, flags: CGEventFlags = []) -> Bool {
    guard postKey(code, down: true, flags: flags) else { return false }
    return postKey(code, down: false, flags: flags)
}

func postKey(_ code: Int, down: Bool, flags: CGEventFlags = []) -> Bool {
    guard let source = CGEventSource(stateID: .hidSystemState),
          let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down) else { return false }
    event.flags = code == kVK_Function && !down ? [] : flags
    event.post(tap: .cghidEventTap)
    return true
}
