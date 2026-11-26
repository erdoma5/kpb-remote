import XCTest
@testable import KPBRemote

final class VoiceRoutePlanTests: XCTestCase {
    private let weType = "com.tencent.inputmethod.wetype.pinyin"

    func testAlreadyConfiguredRouteRequiresNoChanges() {
        let plan = VoiceRoutePlan(currentInput: 2, targetInput: 2, currentSource: weType, targetSource: weType)

        XCTAssertFalse(plan.changesInput)
        XCTAssertFalse(plan.changesSource)
        XCTAssertFalse(plan.changesSystemSettings)
    }

    func testMicrophoneAndInputSourceChangesAreIndependent() {
        let inputOnly = VoiceRoutePlan(currentInput: 1, targetInput: 2, currentSource: weType, targetSource: weType)
        let sourceOnly = VoiceRoutePlan(currentInput: 2, targetInput: 2, currentSource: "com.apple.inputmethod.SCIM", targetSource: weType)

        XCTAssertTrue(inputOnly.changesInput)
        XCTAssertFalse(inputOnly.changesSource)
        XCTAssertTrue(inputOnly.changesSystemSettings)
        XCTAssertFalse(sourceOnly.changesInput)
        XCTAssertTrue(sourceOnly.changesSource)
        XCTAssertTrue(sourceOnly.changesSystemSettings)
    }

    func testChangingBothSettingsUsesOnePreparationPath() {
        let plan = VoiceRoutePlan(currentInput: 1, targetInput: 2, currentSource: "other", targetSource: weType)

        XCTAssertTrue(plan.changesInput)
        XCTAssertTrue(plan.changesSource)
        XCTAssertTrue(plan.changesSystemSettings)
    }
}
