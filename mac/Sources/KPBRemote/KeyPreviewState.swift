import Foundation

struct KeyPreviewPulse: Equatable {
    let key: KPBKey
    let id = UUID()
}

struct KeyPreviewState: Equatable {
    private(set) var isVisible = false
    private(set) var held: Set<KPBKey> = []
    private(set) var pulses: [KPBKey: UUID] = [:]
    private(set) var lastPress: KeyPreviewPulse?
    private(set) var resetID = UUID()

    private var generation: UInt8 = 0
    private var supportsSnapshots = false
    private var legacyVoiceKey: KPBKey?

    var subscription: UInt8 { isVisible ? generation : 0 }

    mutating func setVisible(_ visible: Bool) {
        guard isVisible != visible else { return }
        isVisible = visible
        if visible { generation = generation == .max ? 1 : generation + 1 }
        resetPressedKeys()
    }

    mutating func disconnect() {
        supportsSnapshots = false
        resetPressedKeys()
    }

    mutating func receiveSnapshot(_ payload: Data) {
        // An empty payload advertises support before either side sends preview state.
        guard let subscription = payload.first else {
            guard !supportsSnapshots else { return }
            supportsSnapshots = true
            resetPressedKeys()
            return
        }
        guard supportsSnapshots, isVisible, subscription == self.subscription,
              payload.count <= KPBKey.allCases.count + 1 else { return }
        let keys = payload.dropFirst().compactMap(KPBKey.init(rawValue:))
        guard keys.count == payload.count - 1, !keys.contains(where: \.systemReserved) else { return }
        updateHeld(Set(keys))
    }

    mutating func reportLegacyHeld(_ keys: Set<KPBKey>) {
        guard isVisible, !supportsSnapshots else { return }
        updateHeld(keys.union([legacyVoiceKey].compactMap { $0 }))
    }

    mutating func reportLegacyTap(_ key: KPBKey) {
        guard isVisible, !supportsSnapshots, !held.contains(key) else { return }
        flash(key)
    }

    mutating func reportLegacyVoice(_ key: KPBKey?) {
        guard isVisible, !supportsSnapshots, legacyVoiceKey != key else { return }
        var keys = held
        if let legacyVoiceKey { keys.remove(legacyVoiceKey) }
        if let key { keys.insert(key) }
        legacyVoiceKey = key
        updateHeld(keys)
    }

    private mutating func updateHeld(_ keys: Set<KPBKey>) {
        for key in keys.subtracting(held).sorted(by: { $0.rawValue < $1.rawValue }) {
            // Keep a minimum visual press even when down and up share a UI frame.
            flash(key)
        }
        held = keys
    }

    private mutating func flash(_ key: KPBKey) {
        let press = KeyPreviewPulse(key: key)
        pulses[key] = press.id
        lastPress = press
    }

    mutating func resetPressedKeys() {
        held.removeAll()
        pulses.removeAll()
        lastPress = nil
        legacyVoiceKey = nil
        resetID = UUID()
    }
}
