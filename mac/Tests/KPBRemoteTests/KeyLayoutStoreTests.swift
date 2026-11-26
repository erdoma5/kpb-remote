import XCTest
@testable import KPBRemote

final class KeyLayoutStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "KPBRemoteTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testFreshInstallLoadsRecommendedLayout() {
        let layout = KeyLayoutStore(defaults: defaults).load()

        XCTAssertEqual(layout.voiceKey, .r1)
        XCTAssertEqual(layout.bindings[.a], .mouseLeftClick)
        XCTAssertEqual(layout.bindings[.x], .undo)
        XCTAssertEqual(layout.bindings[.y], .backspace)
        XCTAssertEqual(layout.bindings[.l1], .tab)
        XCTAssertEqual(layout.bindings[.select], .modifier)
        XCTAssertEqual(layout.bindings[.start], RemoteAction.none)
        XCTAssertEqual(layout.bindings[.custom1], .streamControls)
        XCTAssertEqual(layout.bindings[.custom2], .keyGuide)
        XCTAssertTrue(defaults.bool(forKey: "usesRecommendedLayout"))
        XCTAssertTrue(defaults.bool(forKey: "usesSwappedXYLayout"))
    }

    func testCustomLayoutSurvivesReload() {
        let store = KeyLayoutStore(defaults: defaults)
        store.save(voiceKey: .r2, bindings: [.a: .copy, .b: .paste, .start: .modifier])

        let restored = store.load()

        XCTAssertEqual(restored.voiceKey, .r2)
        XCTAssertEqual(restored.bindings[.a], .copy)
        XCTAssertEqual(restored.bindings[.b], .paste)
        XCTAssertEqual(restored.bindings[.start], .modifier)
        XCTAssertEqual(restored.bindings[.up], .mouseUp)
    }

    func testLegacyXYBindingsMigrateToRecommendedActions() {
        defaults.set(true, forKey: "usesRecommendedLayout")
        defaults.set(["7": RemoteAction.backspace.rawValue, "8": RemoteAction.undo.rawValue], forKey: "bindings")

        let layout = KeyLayoutStore(defaults: defaults).load()

        XCTAssertEqual(layout.bindings[.x], .undo)
        XCTAssertEqual(layout.bindings[.y], .backspace)
    }

    func testPersistedSingleReturnLoadsAndInvalidActionsAreIgnored() {
        let store = KeyLayoutStore(defaults: defaults)
        store.save(voiceKey: .r1, bindings: [:])
        defaults.set([
            "5": RemoteAction.voice.rawValue,
            "6": RemoteAction.escape.rawValue,
            "7": RemoteAction.returnKey.rawValue,
            "15": RemoteAction.copy.rawValue
        ], forKey: "bindings")

        let layout = store.load()

        XCTAssertEqual(layout.bindings[.a], .mouseLeftClick)
        XCTAssertEqual(layout.bindings[.b], .escape)
        XCTAssertEqual(layout.bindings[.x], .returnKey)
        XCTAssertNil(layout.bindings[.aya])
    }

    func testCustomSingleKeyShortcutSurvivesReloadAndCanBeCleared() {
        let store = KeyLayoutStore(defaults: defaults)
        var shortcut = KeyboardShortcut.returnKey
        shortcut.command = true
        store.save(voiceKey: .r1, bindings: [.a: .mouseLeftClick], customKeyShortcuts: [.a: shortcut])

        let loaded = store.load()
        XCTAssertEqual(loaded.customKeyShortcuts[.a], shortcut)
        XCTAssertEqual(loaded.bindings[.a], .mouseLeftClick)

        store.save(voiceKey: .r1, bindings: [.a: .returnKey], customKeyShortcuts: [:])
        let replaced = store.load()
        XCTAssertTrue(replaced.customKeyShortcuts.isEmpty)
        XCTAssertEqual(replaced.bindings[.a], .returnKey)
    }

    func testLegacyStartMenuMovesToCustom1() {
        let store = KeyLayoutStore(defaults: defaults)
        store.save(voiceKey: .r1, bindings: [.start: .streamControls])
        defaults.set(false, forKey: "usesDirectionalInputLayout")

        let layout = store.load()

        XCTAssertEqual(layout.bindings[.start], RemoteAction.none)
        XCTAssertEqual(layout.bindings[.custom1], .streamControls)
        XCTAssertTrue(defaults.bool(forKey: "usesDirectionalInputLayout"))
    }

    func testLegacyCustom2MenuMovesToKeyGuide() {
        let store = KeyLayoutStore(defaults: defaults)
        store.save(voiceKey: .r1, bindings: [.custom2: .streamControls])
        defaults.set(false, forKey: "usesEditingNavigationLayout")

        let layout = store.load()

        XCTAssertEqual(layout.bindings[.custom2], .keyGuide)
        XCTAssertTrue(defaults.bool(forKey: "usesEditingNavigationLayout"))
    }

    func testEqualCanBeSavedAsVoiceKey() {
        let store = KeyLayoutStore(defaults: defaults)
        store.save(voiceKey: .equal, bindings: KPBChord.recommended)

        XCTAssertEqual(store.load().voiceKey, .equal)
    }

    func testCustomChordRoundTrip() {
        let store = KeyLayoutStore(defaults: defaults)
        let chord = KPBChord(modifier: .start, key: .a, shortcut: .selectAll)
        store.saveCustomChords([chord])

        let restored = store.loadCustomChords()

        XCTAssertEqual(restored, [chord])
    }

    func testDisabledChordIDsSurviveReload() {
        let store = KeyLayoutStore(defaults: defaults)
        let disabledIDs: Set<String> = ["14-5", "13-6"]
        store.saveDisabledChordIDs(disabledIDs)

        XCTAssertEqual(store.loadDisabledChordIDs(), disabledIDs)
        XCTAssertEqual(store.load().disabledChordIDs, disabledIDs)
    }

    func testRemovedChordIDsSurviveReload() {
        let store = KeyLayoutStore(defaults: defaults)
        let removedIDs: Set<String> = ["14-5", "13-6"]
        store.saveRemovedChordIDs(removedIDs)

        XCTAssertEqual(store.loadRemovedChordIDs(), removedIDs)
        XCTAssertEqual(store.load().removedChordIDs, removedIDs)
    }

    func testReservedVoiceKeyFallsBackToR1() {
        defaults.set(Int(KPBKey.power.rawValue), forKey: "voiceKey")

        XCTAssertEqual(KeyLayoutStore(defaults: defaults).load().voiceKey, .r1)
    }
}
