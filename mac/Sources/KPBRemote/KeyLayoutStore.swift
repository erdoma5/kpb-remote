import Foundation

struct RemoteKeyLayout {
    let voiceKey: KPBKey
    let bindings: [KPBKey: RemoteAction]
    let customKeyShortcuts: [KPBKey: KeyboardShortcut]
    let customChords: [KPBChord]
    let disabledChordIDs: Set<String>
    let removedChordIDs: Set<String>
}

final class KeyLayoutStore {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> RemoteKeyLayout {
        let migrating = !defaults.bool(forKey: "usesRecommendedLayout")
        let migratingBackspace = !defaults.bool(forKey: "usesBackspaceLayout")
        let migratingUndo = !defaults.bool(forKey: "usesUndoLayout")
        let migratingDisplays = !defaults.bool(forKey: "usesDisplayShortcutLayout")
        let migratingStart = !defaults.bool(forKey: "usesStartMenuLayout")
        let migratingOverview = !defaults.bool(forKey: "usesWindowOverviewLayout")
        let migratingXY = !defaults.bool(forKey: "usesSwappedXYLayout")
        let migratingDirectionalInput = !defaults.bool(forKey: "usesDirectionalInputLayout")
        let migratingEditingNavigation = !defaults.bool(forKey: "usesEditingNavigationLayout")
        let previousDefaults: [KPBKey: RemoteAction] = [.up: .up, .down: .down, .left: .left, .right: .right]
        let previousOverviewBindings: [KPBKey: RemoteAction] = [
            .custom1: .previousDisplay, .custom2: .nextDisplay
        ]
        var voiceKey = KPBKey(rawValue: UInt8(clamping: defaults.integer(forKey: "voiceKey"))) ?? .r1
        if voiceKey.systemReserved { voiceKey = .r1 }
        var bindings = KPBChord.recommended
        let customKeyShortcuts = loadCustomKeyShortcuts()
        let storedBindings = defaults.dictionary(forKey: "bindings") as? [String: String] ?? [:]
        for (id, value) in storedBindings {
            let action = value == "cancelOrStop" ? RemoteAction.escape : RemoteAction(rawValue: value)
            guard let raw = UInt8(id), let key = KPBKey(rawValue: raw), !key.systemReserved,
                  let action, action != .voice
            else { continue }
            if migratingBackspace, key == .x, action == .copy { continue }
            if migratingUndo, key == .y, action == .paste { continue }
            if migratingDisplays && ((key == .custom1 && action == .keyGuide) ||
                                     (key == .custom2 && action == .streamControls)) { continue }
            if migratingStart && key == .start && action == .modifier { continue }
            if migratingOverview && action == previousOverviewBindings[key] { continue }
            if migratingXY && ((key == .x && action == .backspace) || (key == .y && action == .undo)) { continue }
            if migratingDirectionalInput && key == .start && action == .streamControls { continue }
            if migratingEditingNavigation && key == .custom2 && action == .streamControls { continue }
            if !migrating || action != previousDefaults[key] { bindings[key] = action }
        }
        if migrating || migratingBackspace || migratingUndo || migratingDisplays || migratingStart || migratingOverview || migratingXY ||
            migratingDirectionalInput || migratingEditingNavigation || storedBindings.values.contains("cancelOrStop") {
            save(voiceKey: voiceKey, bindings: bindings, customKeyShortcuts: customKeyShortcuts)
        }
        return RemoteKeyLayout(voiceKey: voiceKey, bindings: bindings, customKeyShortcuts: customKeyShortcuts,
                               customChords: loadCustomChords(), disabledChordIDs: loadDisabledChordIDs(), removedChordIDs: loadRemovedChordIDs())
    }

    private func loadCustomKeyShortcuts() -> [KPBKey: KeyboardShortcut] {
        guard let data = defaults.data(forKey: "customKeyShortcuts"),
              let shortcuts = try? JSONDecoder().decode([KPBKey: KeyboardShortcut].self, from: data) else { return [:] }
        return shortcuts.filter { !$0.key.systemReserved && UInt16(exactly: $0.value.keyCode) != nil }
    }

    func loadDisabledChordIDs() -> Set<String> {
        Set(defaults.stringArray(forKey: "disabledChordIDs") ?? [])
    }

    func saveDisabledChordIDs(_ ids: Set<String>) {
        defaults.set(ids.sorted(), forKey: "disabledChordIDs")
    }

    func loadRemovedChordIDs() -> Set<String> {
        Set(defaults.stringArray(forKey: "removedChordIDs") ?? [])
    }

    func saveRemovedChordIDs(_ ids: Set<String>) {
        defaults.set(ids.sorted(), forKey: "removedChordIDs")
    }

    func loadCustomChords() -> [KPBChord] {
        guard let data = defaults.data(forKey: "customChords") else { return [] }
        return (try? JSONDecoder().decode([KPBChord].self, from: data)) ?? []
    }

    func saveCustomChords(_ chords: [KPBChord]) {
        let data = try? JSONEncoder().encode(chords)
        defaults.set(data, forKey: "customChords")
    }

    func save(voiceKey: KPBKey, bindings: [KPBKey: RemoteAction], customKeyShortcuts: [KPBKey: KeyboardShortcut] = [:]) {
        defaults.set(Int(voiceKey.rawValue), forKey: "voiceKey")
        defaults.set(Dictionary(uniqueKeysWithValues: bindings.map { (String($0.key.rawValue), $0.value.rawValue) }), forKey: "bindings")
        defaults.set(try? JSONEncoder().encode(customKeyShortcuts), forKey: "customKeyShortcuts")
        defaults.set(true, forKey: "usesRecommendedLayout")
        defaults.set(true, forKey: "usesBackspaceLayout")
        defaults.set(true, forKey: "usesUndoLayout")
        defaults.set(true, forKey: "usesDisplayShortcutLayout")
        defaults.set(true, forKey: "usesStartMenuLayout")
        defaults.set(true, forKey: "usesWindowOverviewLayout")
        defaults.set(true, forKey: "usesSwappedXYLayout")
        defaults.set(true, forKey: "usesDirectionalInputLayout")
        defaults.set(true, forKey: "usesEditingNavigationLayout")
    }
}
