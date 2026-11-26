import ApplicationServices
import Carbon
import Foundation

struct KeyboardShortcut: Codable, Hashable {
    struct Key: Identifiable {
        let code: Int
        let title: String
        var id: Int { code }
    }

    var keyCode: Int
    var command = false
    var shift = false
    var option = false
    var control = false

    static let selectAll = KeyboardShortcut(keyCode: kVK_ANSI_A, command: true)
    static let returnKey = KeyboardShortcut(keyCode: kVK_Return)
    var isReturn: Bool { keyCode == kVK_Return || keyCode == kVK_ANSI_KeypadEnter }
    static let keys: [Key] = {
        let letterCodes = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26]
        let letterNames = ["A", "S", "D", "F", "H", "G", "Z", "X", "C", "V", "B", "Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P", "L", "J", "K", "N", "M"]
        let letters = zip(letterCodes, letterNames).map { Key(code: $0, title: $1) }
        let digitCodes = [29, 18, 19, 20, 21, 23, 22, 26, 28, 25]
        let digits = digitCodes.enumerated().map { Key(code: $1, title: String($0)) }
        let functionCodes = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        let functions = functionCodes.enumerated().map { Key(code: $1, title: "F\($0 + 1)") }
        let navigation = [
            Key(code: kVK_Return, title: "回车 ⏎"), Key(code: kVK_ANSI_KeypadEnter, title: "小键盘 Enter"),
            Key(code: kVK_Escape, title: "Esc"),
            Key(code: kVK_Tab, title: "Tab"), Key(code: kVK_Space, title: "Space"),
            Key(code: kVK_Delete, title: "Backspace"), Key(code: kVK_ForwardDelete, title: "Forward Delete"),
            Key(code: kVK_UpArrow, title: "↑"), Key(code: kVK_DownArrow, title: "↓"),
            Key(code: kVK_LeftArrow, title: "←"), Key(code: kVK_RightArrow, title: "→"),
            Key(code: kVK_PageUp, title: "PageUp"), Key(code: kVK_PageDown, title: "PageDown"),
            Key(code: kVK_Home, title: "Home"), Key(code: kVK_End, title: "End")
        ]
        let punctuation = [
            Key(code: kVK_ANSI_Minus, title: "-"), Key(code: kVK_ANSI_Equal, title: "="),
            Key(code: kVK_ANSI_LeftBracket, title: "["), Key(code: kVK_ANSI_RightBracket, title: "]"),
            Key(code: kVK_ANSI_Backslash, title: "\\"), Key(code: kVK_ANSI_Semicolon, title: ";"),
            Key(code: kVK_ANSI_Quote, title: "'"), Key(code: kVK_ANSI_Grave, title: "`"),
            Key(code: kVK_ANSI_Comma, title: ","), Key(code: kVK_ANSI_Period, title: "."),
            Key(code: kVK_ANSI_Slash, title: "/")
        ]
        return letters + digits + functions + navigation + punctuation
    }()

    var flags: CGEventFlags {
        var flags: CGEventFlags = []
        if command { flags.insert(.maskCommand) }
        if shift { flags.insert(.maskShift) }
        if option { flags.insert(.maskAlternate) }
        if control { flags.insert(.maskControl) }
        return flags
    }

    var title: String {
        let modifiers = [(command, "⌘"), (shift, "⇧"), (option, "⌥"), (control, "⌃")]
            .filter(\.0).map(\.1).joined()
        let key = Self.keys.first { $0.code == keyCode }?.title ?? "KeyCode \(keyCode)"
        return modifiers + key
    }

    func perform() -> String {
        guard AXIsProcessTrusted() else { return "请授权 Mac 辅助功能" }
        guard CGKeyCode(exactly: keyCode) != nil, keyTap(keyCode, flags: flags) else { return "无法发送快捷键" }
        return title
    }
}
