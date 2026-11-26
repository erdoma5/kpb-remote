import XCTest
@testable import KPBRemote

final class KeyboardShortcutTests: XCTestCase {
    func testReturnPresetAndModifiedReturnAreRecognized() {
        let plain = KeyboardShortcut.returnKey
        var modified = plain
        modified.shift = true

        XCTAssertEqual(RemoteAction.returnKey.keyboardShortcut, plain)
        XCTAssertTrue(plain.isReturn)
        XCTAssertTrue(modified.isReturn)
        XCTAssertEqual(modified.title, "⇧回车 ⏎")
        XCTAssertFalse(KeyboardShortcut.selectAll.isReturn)
    }

    func testSelectAllShortcut() {
        XCTAssertEqual(KeyboardShortcut.selectAll.title, "⌘A")
        XCTAssertEqual(KeyboardShortcut.selectAll.flags, .maskCommand)
    }

    func testKeyCatalogUsesCarbonKeyCodes() {
        XCTAssertEqual(KeyboardShortcut.keys.first { $0.title == "S" }?.code, 1)
        XCTAssertEqual(KeyboardShortcut.keys.first { $0.title == "Z" }?.code, 6)
        XCTAssertEqual(KeyboardShortcut.keys.first { $0.title == "1" }?.code, 18)
        XCTAssertEqual(KeyboardShortcut.keys.first { $0.title == "F2" }?.code, 120)
    }

    func testCombinedModifiers() {
        let shortcut = KeyboardShortcut(keyCode: 0, command: true, shift: true, option: true, control: true)

        XCTAssertEqual(shortcut.title, "⌘⇧⌥⌃A")
        XCTAssertEqual(shortcut.flags, [.maskCommand, .maskShift, .maskAlternate, .maskControl])
    }
}
