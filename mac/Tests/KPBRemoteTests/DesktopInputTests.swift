import ApplicationServices
import XCTest
@testable import KPBRemote

final class DesktopInputTests: XCTestCase {
    func testUnknownOrDifferentAccessibilityElementsDoNotMatch() {
        let original = AXUIElementCreateApplication(100)
        let same = AXUIElementCreateApplication(100)
        let different = AXUIElementCreateApplication(101)
        XCTAssertTrue(DesktopInput.matchesAccessibilityElement(original, same))
        XCTAssertFalse(DesktopInput.matchesAccessibilityElement(original, different))
        XCTAssertFalse(DesktopInput.matchesAccessibilityElement(original, nil))
        XCTAssertFalse(DesktopInput.matchesAccessibilityElement(nil, same))
        XCTAssertFalse(DesktopInput.matchesAccessibilityElement(nil, nil))
    }

    func testTranscriptionMustInsertTextAtTheOriginalCaretOrSelection() {
        let replacement = NSRange(location: 2, length: 2)
        XCTAssertEqual(DesktopInput.insertedText(in: "😀语音。", replacing: replacement, of: "😀草稿。"), "语音")
        XCTAssertNil(DesktopInput.insertedText(in: "🌈语音。", replacing: replacement, of: "😀草稿。"))
        XCTAssertNil(DesktopInput.insertedText(in: "😀草稿。", replacing: replacement, of: "😀草稿。"))
        XCTAssertNil(DesktopInput.insertedText(in: "😀。", replacing: replacement, of: "😀草稿。"))

        let end = NSRange(location: 2, length: 0)
        XCTAssertEqual(DesktopInput.insertedText(in: "😀语音", replacing: end, of: "😀"), "语音")
        XCTAssertNil(DesktopInput.insertedText(in: "😀  ", replacing: end, of: "😀"))
        XCTAssertNil(DesktopInput.insertedText(in: "😀语音", replacing: NSRange(location: NSNotFound, length: 1), of: "😀"))
    }
}
