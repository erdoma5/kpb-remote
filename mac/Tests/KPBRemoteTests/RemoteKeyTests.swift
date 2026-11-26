import XCTest
@testable import KPBRemote

final class RemoteKeyTests: XCTestCase {
    func testStartDirectionsUseNativeArrowActions() {
        let chords = Dictionary(uniqueKeysWithValues: KPBChord.layout.filter { $0.modifier == .start }.map { ($0.key, $0.action) })

        XCTAssertEqual(chords[.up], .up)
        XCTAssertEqual(chords[.down], .down)
        XCTAssertEqual(chords[.left], .left)
        XCTAssertEqual(chords[.right], .right)
    }

    func testSelectAandBKeepSystemActionsWithoutClipboardDefaults() {
        XCTAssertEqual(KPBChord.layout.first { $0.modifier == .select && $0.key == .a }?.action, .returnKey)
        XCTAssertEqual(KPBChord.layout.first { $0.modifier == .select && $0.key == .b }?.shortcut, .selectAll)
        XCTAssertFalse(KPBChord.layout.contains { $0.action == .copy || $0.action == .paste })
        XCTAssertEqual(KPBChord.layout.first { $0.modifier == .select && $0.key == .x }?.action, .redo)
        XCTAssertEqual(KPBChord.layout.first { $0.modifier == .select && $0.key == .y }?.action, .forwardDelete)
        XCTAssertEqual(KPBChord.layout.first { $0.modifier == .select && $0.key == .up }?.action, .pageUp)
        XCTAssertEqual(KPBChord.layout.first { $0.modifier == .select && $0.key == .down }?.action, .pageDown)
        XCTAssertEqual(KPBChord.layout.first { $0.modifier == .select && $0.key == .left }?.action, .home)
        XCTAssertEqual(KPBChord.layout.first { $0.modifier == .select && $0.key == .right }?.action, .end)
    }

    func testCustomChordsOverrideDefaultsAndAddNewMappings() {
        let replacement = KPBChord(modifier: .select, key: .b, action: .copy)
        let addition = KPBChord(modifier: .start, key: .a, shortcut: .selectAll)

        let resolved = KPBChord.resolved(custom: [replacement, addition], disabledIDs: [])

        XCTAssertEqual(resolved.first { $0.id == replacement.id }, replacement)
        XCTAssertTrue(resolved.contains(addition))
        XCTAssertEqual(resolved.count, KPBChord.layout.count + 1)
    }

    func testChangingChordIdentityRemovesOriginalAndEnablesReplacement() {
        let original = KPBChord.layout.first { $0.modifier == .select && $0.key == .b }!
        let replacement = KPBChord(modifier: .start, key: .a, shortcut: .selectAll)
        var custom: [KPBChord] = []
        var disabledIDs: Set<String> = [original.id, replacement.id]
        var removedIDs: Set<String> = []

        KPBChord.upsert(replacement, replacing: original.id, custom: &custom,
                        disabledIDs: &disabledIDs, removedIDs: &removedIDs)

        XCTAssertEqual(custom, [replacement])
        XCTAssertTrue(removedIDs.contains(original.id))
        XCTAssertFalse(removedIDs.contains(replacement.id))
        XCTAssertFalse(disabledIDs.contains(original.id))
        XCTAssertFalse(disabledIDs.contains(replacement.id))
    }

    func testEditingDisabledChordInPlaceKeepsItDisabled() {
        let chord = KPBChord(modifier: .select, key: .b, action: .copy)
        var custom: [KPBChord] = []
        var disabledIDs: Set<String> = [chord.id]
        var removedIDs: Set<String> = [chord.id]

        KPBChord.upsert(chord, replacing: chord.id, custom: &custom,
                        disabledIDs: &disabledIDs, removedIDs: &removedIDs)

        XCTAssertEqual(custom, [chord])
        XCTAssertTrue(disabledIDs.contains(chord.id))
        XCTAssertTrue(removedIDs.isEmpty)
    }

    func testDisabledDefaultAndCustomChordsAreHidden() {
        let defaultChord = KPBChord.layout.first { $0.modifier == .select && $0.key == .b }!
        let customChord = KPBChord(modifier: .start, key: .a, shortcut: .selectAll)

        let resolved = KPBChord.resolved(custom: [customChord], disabledIDs: [defaultChord.id, customChord.id])

        XCTAssertFalse(resolved.contains { $0.id == defaultChord.id })
        XCTAssertFalse(resolved.contains(customChord))
    }

    func testRemovedChordsAreHiddenButDisabledChordsRemainConfigurable() {
        let defaultChord = KPBChord.layout.first { $0.modifier == .select && $0.key == .b }!
        let customChord = KPBChord(modifier: .start, key: .a, shortcut: .selectAll)

        let configurable = KPBChord.resolved(custom: [customChord])
        let remaining = KPBChord.resolved(custom: [customChord], removedIDs: [defaultChord.id, customChord.id])

        XCTAssertTrue(configurable.contains { $0.id == defaultChord.id })
        XCTAssertTrue(configurable.contains(customChord))
        XCTAssertFalse(remaining.contains { $0.id == defaultChord.id })
        XCTAssertFalse(remaining.contains(customChord))
    }

    func testEveryRecommendedChordCanBeRepresentedByEditor() {
        for chord in KPBChord.layout {
            XCTAssertTrue(KPBChord.modifierKeys.contains(chord.modifier), chord.title)
            XCTAssertTrue(KPBChord.actionKeys(for: chord.modifier).contains(chord.key), chord.title)
        }
    }

    func testShoulderKeysAreActionKeysButNotModifiers() {
        for key in [KPBKey.l1, .r1, .l2, .r2] {
            XCTAssertTrue(KPBChord.actionKeys.contains(key))
            XCTAssertFalse(KPBChord.modifierKeys.contains(key))
        }
        XCTAssertFalse(KPBChord.actionKeys(for: .start).contains(.start))
        XCTAssertTrue(KPBChord.actionKeys(for: .select).contains(.start))
    }

    func testRepeatTargetStopsWhenEitherChordKeyIsReleased() {
        let target = KeyRepeatTarget(key: .y, modifier: .select)

        XCTAssertTrue(target.isHeld(in: [.select, .y]))
        XCTAssertFalse(target.isHeld(in: [.y]))
        XCTAssertFalse(target.isHeld(in: [.select]))
        XCTAssertTrue(target.includes(.select))
        XCTAssertTrue(target.includes(.y))
        XCTAssertFalse(target.includes(.a))
    }

    func testSingleKeyRepeatDoesNotRequireAModifier() {
        let target = KeyRepeatTarget(key: .y, modifier: nil)

        XCTAssertTrue(target.isHeld(in: [.y]))
        XCTAssertFalse(target.isHeld(in: []))
        XCTAssertFalse(target.includes(.select))
    }

    func testEqualIsConfigurableWhileOtherSystemKeysStayReserved() {
        XCTAssertFalse(KPBKey.equal.systemReserved)
        XCTAssertTrue(KPBKey.aya.systemReserved)
        XCTAssertTrue(KPBKey.volumeDown.systemReserved)
        XCTAssertTrue(KPBKey.volumeUp.systemReserved)
        XCTAssertTrue(KPBKey.power.systemReserved)
    }

    func testSelectStartRemainsMissionControl() {
        let chord = KPBChord.layout.first { $0.modifier == .select && $0.key == .start }

        XCTAssertEqual(chord?.action, .missionControl)
    }
}
