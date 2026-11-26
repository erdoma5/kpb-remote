import AppKit
import ApplicationServices
import Carbon
import Foundation
import Network

final class RemoteModel: ObservableObject {
    static let selectionShortcut = "A + 方向键"
    private static let selectionModifiers: Set<KPBKey> = [.a]

    private struct BackspaceRepeat {
        let key: KPBKey
        let modifier: KPBKey?
        let action: RemoteAction
        let focus: DesktopInput.Target
        var next: TimeInterval
        var isRepeating = false

        var target: KeyRepeatTarget { KeyRepeatTarget(key: key, modifier: modifier) }
    }

    private struct DirectionRepeat {
        let chord: KPBChord
        var next: TimeInterval
    }

    private struct PendingReturn {
        let shortcut: KeyboardShortcut
        let focus: DesktopInput.ReturnTarget
        let keys: String
    }

    private struct ActionFeedback: Equatable {
        let title: String
        let keys: String
    }

    let screen: ScreenBroadcast
    @Published private(set) var connected = false
    @Published private(set) var listening = false
    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    @Published private(set) var message = "正在启动…"
    @Published private(set) var addresses = ""
    @Published private(set) var pairingCode: String
    @Published private(set) var devices: [AudioDevice] = []
    @Published private(set) var voiceKey: KPBKey
    @Published private(set) var bindings: [KPBKey: RemoteAction] = [:]
    @Published private(set) var customKeyShortcuts: [KPBKey: KeyboardShortcut] = [:]
    @Published private(set) var customChords: [KPBChord] = []
    @Published private(set) var disabledChordIDs: Set<String> = []
    @Published private(set) var removedChordIDs: Set<String> = []
    @Published private(set) var keyPreview = KeyPreviewState()
    @Published private(set) var recording = false
    @Published private(set) var testingAudio = false
    @Published private(set) var settingUpBlackHole = false
    @Published private(set) var weTypeAvailable = false
    @Published private(set) var dictationShortcutEnabled = false
    @Published var audioDeviceID: String {
        didSet { defaults.set(audioDeviceID, forKey: "audioDeviceID") }
    }
    @Published var voiceTool: VoiceTool {
        didSet { defaults.set(voiceTool.rawValue, forKey: "voiceTool") }
    }
    @Published var voiceTapToSend: Bool {
        didSet {
            defaults.set(voiceTapToSend, forKey: "voiceTapToSend")
            if !voiceTapToSend { cancelVoiceReturn() }
            sendVoiceTapConfiguration()
        }
    }

    private let defaults: UserDefaults
    private let layoutStore: KeyLayoutStore
    private let bonjourID: String
    private let server: RemoteServer
    private let audio = AudioBridge()
    private let voice = VoiceSessionController(audio: AudioBridge())
    private var secret: Data
    private var testID: UUID?
    private var willTerminate: NSObjectProtocol?
    private var willSleep: NSObjectProtocol?
    private var reportedHeldKeys: Set<KPBKey> = []
    private var mouseHeldKeys: Set<KPBKey> = []
    private var pointerMotion = PointerMotion()
    private var viewportZoom: CGFloat = 1
    private var lastHeldReport: TimeInterval = 0
    private var heldInputTimer: DispatchSourceTimer?
    private var confirmsKeyReleases = false
    private var supportsScreenViewport = false
    private var prefersDetailedVideo = false
    private var pendingScreenTag: Wire.ScreenSessionTag?
    private var backspaceRepeat: BackspaceRepeat?
    private var directionRepeat: DirectionRepeat?
    private var selectionButtons: Set<KPBKey> = []
    private var selectionChordActive = false
    private var selectionDirections: Set<MouseDirection> = []
    private var selectionDrag: MouseControl.LeftDrag?
    private var heldFeedback: ActionFeedback?
    private var heldChords: [KPBKey: KPBChord] = [:]
    private var dispatchedChords: Set<KPBKey> = []
    private var pendingReturns: [KPBKey: PendingReturn] = [:]
    private var pendingVoicePress: (focus: DesktopInput.ReturnTarget, deadline: TimeInterval)?
    private var pendingMissionControl = false
    private var awaitingKeyRelease = false
    private var inputBlockMessage: String?

    init(defaults: UserDefaults = .standard, server: RemoteServer = RemoteServer()) {
        self.defaults = defaults
        self.server = server
        screen = ScreenBroadcast(defaults: defaults)
        let identity = defaults.string(forKey: "bonjourID") ?? UUID().uuidString
        bonjourID = identity
        let stored = defaults.string(forKey: "pairingCode").flatMap(Self.decodeCode)
        let secret = stored ?? Wire.secret()
        self.secret = secret
        pairingCode = Self.encodeCode(secret)
        layoutStore = KeyLayoutStore(defaults: defaults)
        let layout = layoutStore.load()
        voiceKey = layout.voiceKey
        bindings = layout.bindings
        customKeyShortcuts = layout.customKeyShortcuts
        customChords = layout.customChords
        disabledChordIDs = layout.disabledChordIDs
        removedChordIDs = layout.removedChordIDs
        audioDeviceID = defaults.string(forKey: "audioDeviceID") ?? ""
        voiceTool = defaults.string(forKey: "voiceTool").flatMap(VoiceTool.init(rawValue:)) ?? .weType
        voiceTapToSend = defaults.object(forKey: "voiceTapToSend") as? Bool ?? true
        defaults.set(pairingCode, forKey: "pairingCode")
        defaults.set(identity, forKey: "bonjourID")
        server.onListening = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.listening = true
                self.message = "等待 KPB 连接"
            case .failed(let error), .waiting(let error):
                self.listening = false
                self.message = "网络：\(error.localizedDescription)"
            default: break
            }
        }
        server.onConnection = { [weak self] connected in
            guard let self else { return }
            self.connected = connected
            if connected {
                self.sendConfiguration()
                self.sendKeyPreviewConfiguration()
                self.setStatus("已连接，语音键 \(self.voiceKey.title)")
            } else {
                self.confirmsKeyReleases = false
                self.supportsScreenViewport = false
                self.prefersDetailedVideo = false
                self.pendingScreenTag = nil
                self.updateKeyPreview { $0.disconnect() }
                self.clearHeldInput()
                self.screen.stop("KPB 已断开")
                self.finishVoice("KPB 已断开")
                self.message = "KPB 已断开"
            }
        }
        server.onPacket = { [weak self] in self?.receive($0) }
        voice.onRecordingChange = { [weak self] in self?.recording = $0 }
        voice.onPreviewChange = { [weak self] active in
            guard let self else { return }
            self.updateKeyPreview { $0.reportLegacyVoice(active ? self.voiceKey : nil) }
        }
        voice.onStatus = { [weak self] text, kind in self?.setStatus(text, kind: kind) }
        voice.onCancelTest = { [weak self] in
            guard let self, let id = self.testID else { return }
            self.finishTest(id, message: "")
        }
        voice.permitsInput = { [weak self] verifyWindow in
            self?.inputPermitted(verifyWindow: verifyWindow) ?? false
        }
        screen.send = { [weak self] type, payload in self?.server.send(type, payload) }
        screen.onControlInvalidated = { [weak self] in
            self?.viewportZoom = 1
            self?.suspendHeldInput()
            self?.finishVoice("串流已结束或画面来源正在切换，录音已结束", stopCapture: true)
        }
        willTerminate = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.updateKeyPreview { $0.resetPressedKeys() }
            self?.clearHeldInput()
            self?.screen.stop()
            self?.finishVoice("已关闭")
        }
        willSleep = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.updateKeyPreview { $0.resetPressedKeys() }
            self?.clearHeldInput()
            self?.screen.stop("Mac 将进入睡眠", notify: .ended)
            self?.finishVoice("Mac 将进入睡眠", stopCapture: true)
        }
        refreshDevices()
        restartServer()
    }

    func action(for key: KPBKey) -> RemoteAction {
        if key.systemReserved { return .none }
        if key == voiceKey { return .voice }
        if customKeyShortcuts[key] != nil { return .none }
        return bindings[key] ?? .none
    }

    func customShortcut(for key: KPBKey) -> KeyboardShortcut? {
        key == voiceKey ? nil : customKeyShortcuts[key]
    }

    func setAction(_ action: RemoteAction, for key: KPBKey) {
        guard !key.systemReserved, !recording,
              action != .modifier || key == .select || key == .start else { return }
        if key == voiceKey && action != .voice { return }
        suspendHeldInput()
        if action == .voice {
            voiceKey = key
        } else {
            customKeyShortcuts.removeValue(forKey: key)
            bindings[key] = action
        }
        saveLayout()
        sendConfiguration()
    }

    func setCustomShortcut(_ shortcut: KeyboardShortcut, for key: KPBKey) {
        guard !key.systemReserved, key != voiceKey, !recording, UInt16(exactly: shortcut.keyCode) != nil else { return }
        suspendHeldInput()
        customKeyShortcuts[key] = shortcut
        saveLayout()
        sendConfiguration()
    }

    func restoreRecommendedLayout() {
        guard !recording else { return }
        stopHeldInput()
        voiceKey = .r1
        bindings = KPBChord.recommended
        customKeyShortcuts = [:]
        customChords = []
        disabledChordIDs = []
        removedChordIDs = []
        layoutStore.saveCustomChords(customChords)
        layoutStore.saveDisabledChordIDs(disabledChordIDs)
        layoutStore.saveRemovedChordIDs(removedChordIDs)
        saveLayout()
        sendConfiguration()
    }

    private func saveLayout() {
        layoutStore.save(voiceKey: voiceKey, bindings: bindings, customKeyShortcuts: customKeyShortcuts)
    }

    private var allChords: [KPBChord] {
        KPBChord.resolved(custom: customChords, disabledIDs: disabledChordIDs, removedIDs: removedChordIDs)
    }

    var configurableChords: [KPBChord] {
        KPBChord.resolved(custom: customChords, removedIDs: removedChordIDs).filter(chordEnabled)
    }

    func chords(for key: KPBKey) -> [KPBChord] {
        configurableChords.filter { $0.key == key || $0.modifier == key }
    }

    func upsertChord(_ chord: KPBChord, replacing originalID: String?) {
        KPBChord.upsert(chord, replacing: originalID, custom: &customChords,
                        disabledIDs: &disabledChordIDs, removedIDs: &removedChordIDs)
        layoutStore.saveCustomChords(customChords)
        layoutStore.saveDisabledChordIDs(disabledChordIDs)
        layoutStore.saveRemovedChordIDs(removedChordIDs)
    }

    func isChordEnabled(_ chord: KPBChord) -> Bool {
        !disabledChordIDs.contains(chord.id)
    }

    func setChordEnabled(_ chord: KPBChord, enabled: Bool) {
        if enabled {
            disabledChordIDs.remove(chord.id)
        } else {
            disabledChordIDs.insert(chord.id)
        }
        layoutStore.saveDisabledChordIDs(disabledChordIDs)
    }

    func removeChord(_ chord: KPBChord) {
        customChords.removeAll { $0.id == chord.id }
        removedChordIDs.insert(chord.id)
        disabledChordIDs.remove(chord.id)
        layoutStore.saveCustomChords(customChords)
        layoutStore.saveDisabledChordIDs(disabledChordIDs)
        layoutStore.saveRemovedChordIDs(removedChordIDs)
    }

    private func chordEnabled(_ chord: KPBChord) -> Bool {
        if chord.modifier == .start {
            return action(for: .start) == .none && customShortcut(for: .start) == nil && action(for: chord.key) != .voice
        }
        return action(for: chord.modifier) == .modifier && action(for: chord.key) != .voice
    }

    var canUseSelectionDrag: Bool { action(for: .a) == .mouseLeftClick }

    func actionTitle(for key: KPBKey) -> String {
        if key == voiceKey && voiceTapToSend { return "按住说话 · 短按发送" }
        return customShortcut(for: key)?.title ?? action(for: key).title
    }

    private var usesSelectionDrag: Bool { confirmsKeyReleases && canUseSelectionDrag }

    func refreshDevices() {
        devices = AudioDevice.loopbacks()
        weTypeAvailable = VoiceRouting.weTypeInstalled
        dictationShortcutEnabled = VoiceRouting.dictationShortcutEnabled
        if !devices.contains(where: { $0.id == audioDeviceID }) {
            audioDeviceID = devices.first(where: \.isBlackHole2ch)?.id
                ?? devices.first(where: \.isKnownLoopback)?.id ?? ""
        }
        addresses = Self.networkAddresses()
    }

    var blackHoleReady: Bool { devices.contains(where: \.isBlackHole2ch) }

    func setUpBlackHole() {
        guard !recording, !testingAudio, !settingUpBlackHole else { return }
        refreshDevices()
        guard !blackHoleReady else { return }
        settingUpBlackHole = true
        message = "正在设置 BlackHole 2ch，请留意 macOS 的管理员确认"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try BlackHoleSetup.run() }
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success:
                    self.waitForBlackHole(until: Date().addingTimeInterval(10))
                case .failure(let error):
                    self.settingUpBlackHole = false
                    self.refreshDevices()
                    self.message = error.localizedDescription
                }
            }
        }
    }

    private func waitForBlackHole(until deadline: Date) {
        refreshDevices()
        if let device = devices.first(where: \.isBlackHole2ch) {
            audioDeviceID = device.id
            settingUpBlackHole = false
            message = "BlackHole 2ch 已启用，可以发送测试音"
        } else if Date() >= deadline {
            settingUpBlackHole = false
            message = "系统尚未识别 BlackHole 2ch，请刷新设备后再试"
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.waitForBlackHole(until: deadline)
            }
        }
    }

    func refreshPermissions() {
        accessibilityGranted = AXIsProcessTrusted()
        screen.refreshPermission()
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        accessibilityGranted = AXIsProcessTrustedWithOptions(options)
        message = accessibilityGranted ? "辅助功能已授权" : "请在系统设置中允许 KPB Remote，授权后返回 App"
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    func openKeyboardSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.keyboard") else { return }
        NSWorkspace.shared.open(url)
    }

    func changePairingCode() {
        secret = Wire.secret()
        pairingCode = Self.encodeCode(secret)
        defaults.set(pairingCode, forKey: "pairingCode")
        if listening {
            server.updateSecret(secret)
            message = "配对码已更换，等待 KPB 重新连接"
        } else {
            restartServer()
        }
    }

    func approvePairing(_ pairing: QuickPairing) {
        pairing.approve(credential: secret)
    }

    func openEqualKeySetup() {
        guard connected else {
            setStatus("请先连接 KPB，再打开掌机设置")
            return
        }
        server.send(Wire.deviceAction, Data([Wire.DeviceAction.equalKeySetup.rawValue]))
    }

    func testAudio() {
        guard !recording, !testingAudio, !settingUpBlackHole, let device = selectedDevice else { return }
        do { try audio.open(device) } catch { message = error.localizedDescription; return }
        let id = UUID()
        testID = id
        testingAudio = true
        message = "正在向 \(device.name) 播放测试音"
        if !audio.testTone(completion: { [weak self] in
            self?.finishTest(id, message: "测试音已播放，请查看所选麦克风的输入电平")
        }) {
            finishTest(id, message: "无法播放测试音")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.finishTest(id, message: "测试音播放超时，请检查所选设备")
        }
    }

    private var selectedDevice: AudioDevice? { devices.first { $0.id == audioDeviceID } }

    private func finishTest(_ id: UUID, message: String) {
        guard testID == id else { return }
        testID = nil
        testingAudio = false
        audio.close()
        self.message = message
    }

    private func restartServer() {
        listening = false
        do { try server.start(secret: secret, bonjourID: bonjourID) }
        catch { message = "无法监听端口 \(Wire.port)：\(error.localizedDescription)" }
    }

    private func sendConfiguration() {
        // Preserve the legacy custom-key bits for older APKs.
        let previous: UInt8 = action(for: .custom1) == .previousDisplay ? 1 : 0
        let next: UInt8 = action(for: .custom2) == .nextDisplay ? 2 : 0
        let leftShoulder: UInt8 = action(for: .l2) == .previousDisplay ? 4 : 0
        let rightShoulder: UInt8 = action(for: .r2) == .nextDisplay ? 8 : 0
        let overview: UInt8 = action(for: .select) == .modifier && voiceKey != .start ? 16 : 0
        screen.displayShortcutMask = previous | next | leftShoulder | rightShoulder | overview
        server.send(Wire.configuration, Data([voiceKey.rawValue]))
        let startMenu = action(for: .start) == .streamControls ? "1" : "0"
        server.send(Wire.deviceAction, Data([Wire.DeviceAction.startMenuConfiguration.rawValue]) + Data(startMenu.utf8))
        sendVoiceTapConfiguration()
    }

    private func sendVoiceTapConfiguration() {
        let enabled = voiceTapToSend ? "1" : "0"
        server.send(Wire.deviceAction, Data([Wire.DeviceAction.voiceTapConfiguration.rawValue]) + Data(enabled.utf8))
    }

    func setKeyPreviewVisible(_ visible: Bool) {
        guard keyPreview.isVisible != visible else { return }
        updateKeyPreview { $0.setVisible(visible) }
        sendKeyPreviewConfiguration()
    }

    private func sendKeyPreviewConfiguration() {
        let subscription = String(keyPreview.subscription)
        server.send(Wire.deviceAction, Data([Wire.DeviceAction.keyPreviewConfiguration.rawValue]) + Data(subscription.utf8))
    }

    private func updateKeyPreview(_ update: (inout KeyPreviewState) -> Void) {
        var next = keyPreview
        update(&next)
        if next != keyPreview { keyPreview = next }
    }

    private func setStatus(_ text: String, kind: Wire.Status = .info) {
        message = text
        server.send(Wire.status, Data([kind.rawValue]) + Data(text.utf8))
    }

    private func sendFeedback(_ phase: Wire.FeedbackPhase, _ feedback: ActionFeedback? = nil) {
        let text = feedback.map { "\($0.title)\n\($0.keys)" } ?? ""
        server.send(Wire.actionFeedback, Data([phase.rawValue]) + Data(text.utf8))
    }

    private func showAction(_ title: String, keys: String) {
        sendFeedback(.pulse, ActionFeedback(title: title, keys: keys))
    }

    private func reportAction(_ result: String, action: RemoteAction? = nil, keys: String) {
        setStatus(result)
        let title = action.flatMap { $0.title == result ? $0.feedbackTitle : nil } ?? result
        showAction(title, keys: keys)
    }

    private func refreshHeldFeedback() {
        let next: ActionFeedback?
        if selectionDrag != nil {
            next = ActionFeedback(title: "拖选中", keys: Self.selectionShortcut)
        } else if selectionChordActive {
            next = ActionFeedback(title: "准备拖选", keys: "A")
        } else if let repetition = directionRepeat {
            next = ActionFeedback(title: repetition.chord.action.feedbackTitle, keys: repetition.chord.title)
        } else if let delete = backspaceRepeat, delete.isRepeating {
            next = ActionFeedback(title: "连续删除", keys: delete.key.title)
        } else if !mouseHeldKeys.isEmpty {
            let keys = mouseHeldKeys.sorted { $0.rawValue < $1.rawValue }.map(\.title).joined(separator: " ")
            next = ActionFeedback(title: "移动指针", keys: keys)
        } else {
            next = nil
        }
        guard next != heldFeedback else { return }
        heldFeedback = next
        sendFeedback(next == nil ? .ended : .held, next)
    }

    private func receive(_ packet: Data) {
        guard let type = packet.first else { return }
        switch type {
        case Wire.keyTap, Wire.voiceStart:
            guard packet.count == 2, let key = KPBKey(rawValue: packet[packet.startIndex + 1]), !key.systemReserved else { return }
            if type == Wire.voiceStart {
                guard key == voiceKey else { sendConfiguration(); setStatus("语音键已改为 \(voiceKey.title)", kind: .stopCapture); return }
                pendingVoicePress = nil
                guard inputPermitted(verifyWindow: true, voiceRequest: true) else { return }
                guard !awaitingKeyRelease else { setStatus("请先松开已按住的键，再开始录音", kind: .stopCapture); return }
                startVoice()
            } else {
                updateKeyPreview { $0.reportLegacyTap(key) }
                let action = action(for: key)
                if (action == .keyGuide || action == .streamControls), heldChords[key] == nil {
                    performTap(for: key)
                    return
                }
                guard inputPermitted(verifyWindow: true), !awaitingKeyRelease else { return }
                if let chord = heldChords[key] {
                    guard dispatchedChords.insert(key).inserted,
                          !recording || (chord.action == .copy && canBackspace) else { return }
                    performChord(chord)
                    return
                }
                if selectionButtons.contains(key) { return }
                if key == .a && usesSelectionDrag && reportedHeldKeys.contains(.a) { return }
                if key.dpadDirection != nil && selectionChordActive { return }
                performTap(for: key)
            }
        case Wire.voiceKeyDown, Wire.voiceKeyTap:
            receiveVoicePress(packet, isTap: type == Wire.voiceKeyTap)
        case Wire.keyPreviewState:
            updateKeyPreview { $0.receiveSnapshot(packet.dropFirst()) }
        case Wire.heldKeys:
            guard packet.count <= KPBKey.allCases.count else { return }
            let keys = packet.dropFirst().compactMap(KPBKey.init(rawValue:))
            guard keys.count == packet.count - 1, !keys.contains(.power) else { return }
            let held = Set(keys.filter { !$0.systemReserved })
            updateKeyPreview { $0.reportLegacyHeld(held) }
            updateHeldInput(held)
        case Wire.keyRelease:
            if packet.count == 1 {
                confirmsKeyReleases = true
            } else if packet.count == 2, confirmsKeyReleases, let key = KPBKey(rawValue: packet[packet.startIndex + 1]) {
                confirmRelease(of: key)
            }
        case Wire.audio:
            guard recording, !voice.isDraining, (2...4080).contains(packet.count), inputPermitted() else { return }
            let payload = packet.dropFirst()
            guard payload.count.isMultiple(of: 2) else { return }
            voice.appendAudio(Data(payload))
        case Wire.voiceStop:
            if packet.count == 1, inputPermitted(verifyWindow: true) {
                voice.stop()
            }
        case Wire.voiceReleased:
            if packet.count == 1 { voice.release() }
        case Wire.voiceCancel:
            if packet.count == 1 {
                cancelVoiceReturn()
                finishVoice("本次录音已结束")
            }
        case Wire.screenSession:
            if packet.count == 6, let tag = Wire.ScreenSessionTag(packet),
               tag.type == Wire.screenOffer || tag.type == Wire.screenStop {
                pendingScreenTag = tag
            }
        case Wire.screenOffer:
            let sessionID = consumeScreenTag(for: Wire.screenOffer)
            if let offer = String(bytes: packet.dropFirst(), encoding: .utf8) {
                screen.acceptOffer(offer, sessionID: sessionID, usesViewport: supportsScreenViewport, detailed: prefersDetailedVideo)
            }
        case Wire.screenStop:
            let sessionID = consumeScreenTag(for: Wire.screenStop)
            if packet.count == 1, screen.stopFromRemote(sessionID: sessionID) {
                updateKeyPreview { $0.reportLegacyHeld([]) }
                clearHeldInput()
                finishVoice("KPB 已停止观看，录音已结束", stopCapture: true)
            }
        case Wire.viewportSupported:
            if packet.count == 1 { supportsScreenViewport = true }
        case Wire.touchClick:
            receiveTouchClick(packet.dropFirst())
        case Wire.viewportZoom:
            if screen.active, packet.count == 3 {
                let zoom = packet.dropFirst().reduce(UInt16(0)) { ($0 << 8) | UInt16($1) }
                if (256...1024).contains(zoom) { viewportZoom = CGFloat(zoom) / 256 }
            }
        case Wire.videoDetail:
            if packet.count == 2 { prefersDetailedVideo = packet.last == 1 }
        default: break
        }
    }

    private func consumeScreenTag(for type: UInt8) -> UInt32? {
        defer { pendingScreenTag = nil }
        guard let tag = pendingScreenTag, tag.type == type else { return nil }
        return tag.id
    }

    private func receiveVoicePress(_ packet: Data, isTap: Bool) {
        guard packet.count == 2, packet.last == voiceKey.rawValue, voiceTapToSend else { return }
        if isTap { updateKeyPreview { $0.reportLegacyTap(voiceKey) } }
        let press = pendingVoicePress
        pendingVoicePress = nil
        guard inputPermitted(verifyWindow: true), !awaitingKeyRelease else { return }
        let key = voiceKey
        let now = ProcessInfo.processInfo.systemUptime
        if !isTap {
            if let focus = DesktopInput.captureReturnFocus() { pendingVoicePress = (focus, now + 1) }
            return
        }
        guard let press, now <= press.deadline, press.focus.isCurrent() else {
            reportAction(AXIsProcessTrusted() ? "窗口或输入焦点已变化，请重新点按 \(key.title)" : "请授权 Mac 辅助功能",
                         keys: key.title)
            return
        }
        voice.submitAfterTranscription { [weak self] in
            guard let self, self.connected, self.voiceTapToSend, self.voiceKey == key,
                  self.inputPermitted(verifyWindow: true), !self.awaitingKeyRelease else { return }
            let result = press.focus.isCurrent() ? KeyboardShortcut.returnKey.perform()
                : "窗口或输入焦点已变化，请重新点按 \(key.title)"
            self.reportAction(result, action: .returnKey, keys: key.title)
        }
    }

    private func cancelVoiceReturn() {
        pendingVoicePress = nil
        voice.cancelSubmission()
    }

    private func receiveTouchClick(_ payload: Data.SubSequence) {
        guard payload.count == 8, selectionDrag == nil,
              inputPermitted(verifyWindow: true), !awaitingKeyRelease else { return }
        let bytes = Array(payload)
        let token = bytes.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let x = UInt16(bytes[4]) << 8 | UInt16(bytes[5])
        let y = UInt16(bytes[6]) << 8 | UInt16(bytes[7])
        guard let position = screen.touchPosition(token: token, x: x, y: y) else { return }
        guard !recording else { return }
        guard AXIsProcessTrusted() else { setStatus("请授权 Mac 辅助功能", kind: .inputPaused); return }
        pendingReturns.removeAll()
        if !MouseControl.click(.left, at: position) { setStatus("无法发送触屏单击", kind: .inputPaused) }
    }

    private func showMissionControl(keys: String) {
        guard let bounds = screen.pointerBounds else {
            setStatus("请在整屏共享中使用窗口总览", kind: .inputPaused)
            return
        }
        guard AXIsProcessTrusted() else {
            setStatus("请授权 Mac 辅助功能", kind: .inputPaused)
            return
        }
        if let point = CGEvent(source: nil)?.location, !bounds.contains(point) {
            CGWarpMouseCursorPosition(CGPoint(x: bounds.midX, y: bounds.midY))
        }
        let app = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        NSWorkspace.shared.openApplication(at: app, configuration: .init()) { [weak self] _, error in
            DispatchQueue.main.async {
                if error == nil { self?.showAction(RemoteAction.missionControl.feedbackTitle, keys: keys) }
                else { self?.setStatus("无法打开调度中心", kind: .inputPaused) }
            }
        }
    }

    private var canBackspace: Bool { voice.canBackspace }

    private func performTap(for key: KPBKey) {
        let action = action(for: key)
        guard key != voiceKey, !recording || (action == .backspace && canBackspace) else { return }
        if let shortcut = customShortcut(for: key) {
            endSelectionDrag()
            dispatchShortcut(shortcut, for: key, keys: key.title)
            return
        }
        if action != .none && action != .modifier { endSelectionDrag() }
        if action == .modifier { showAction("组合键", keys: key.title); return }
        guard action != .none else { return }
        switch action {
        case .returnKey:
            dispatchShortcut(.returnKey, for: key, keys: key.title)
        case .backspace:
            let focus = reportedHeldKeys.contains(key) ? DesktopInput.captureReturnTarget() : nil
            let result = action.perform()
            reportAction(result, action: action, keys: key.title)
            if let focus, result == action.title {
                backspaceRepeat = BackspaceRepeat(key: key, modifier: nil, action: action, focus: focus,
                                                  next: ProcessInfo.processInfo.systemUptime + NSEvent.keyRepeatDelay)
            }
        case .keyGuide:
            let keys: [KPBKey] = [.up, .down, .left, .right, .a, .b, .x, .y, .l1, .r1, .l2, .r2,
                                  .start, .select, .custom1, .custom2, .equal]
            let actions = keys.map { "\($0.title) · \(self.actionTitle(for: $0))" }
            let chords = allChords.filter(chordEnabled).map { "\($0.title) · \($0.actionTitle)" }
            let selection = canUseSelectionDrag ? ["\(Self.selectionShortcut) · 拖选文字"] : []
            showAction("键位提示", keys: key.title)
            server.send(Wire.deviceAction, Data([Wire.DeviceAction.keyGuide.rawValue]) + Data((actions + selection + chords).joined(separator: "\n").utf8))
        case .streamControls:
            showAction("会话菜单", keys: key.title)
            server.send(Wire.deviceAction, Data([Wire.DeviceAction.streamControls.rawValue]))
        case .previousDisplay, .nextDisplay:
            if let reason = screen.stepDisplay(by: action == .previousDisplay ? -1 : 1) {
                reportAction(reason, keys: key.title)
            } else {
                showAction(action.feedbackTitle, keys: key.title)
            }
        case .missionControl:
            showMissionControl(keys: key.title)
        default:
            if action.mouseDirection == nil || !reportedHeldKeys.contains(key) {
                reportAction(action.perform(), action: action, keys: key.title)
            }
        }
    }

    private func performChord(_ chord: KPBChord) {
        if let shortcut = chord.shortcut {
            dispatchShortcut(shortcut, for: chord.key, keys: chord.title)
            return
        }
        switch chord.action {
        case .returnKey:
            dispatchShortcut(.returnKey, for: chord.key, keys: chord.title)
        case .missionControl:
            pendingMissionControl = true
        case .forwardDelete:
            let focus = DesktopInput.captureReturnTarget()
            let result = chord.action.perform()
            reportAction(result, action: chord.action, keys: chord.title)
            if let focus, result == chord.action.title,
               reportedHeldKeys.contains(chord.key) && reportedHeldKeys.contains(chord.modifier) {
                backspaceRepeat = BackspaceRepeat(key: chord.key, modifier: chord.modifier, action: chord.action, focus: focus,
                                                  next: ProcessInfo.processInfo.systemUptime + NSEvent.keyRepeatDelay)
            }
        case .up, .down, .left, .right:
            let result = chord.action.perform()
            reportAction(result, action: chord.action, keys: chord.title)
            if result == chord.action.title,
               reportedHeldKeys.contains(chord.key) && reportedHeldKeys.contains(chord.modifier) {
                directionRepeat = DirectionRepeat(chord: chord,
                                                  next: ProcessInfo.processInfo.systemUptime + NSEvent.keyRepeatDelay)
            }
        default:
            reportAction(chord.action.perform(), action: chord.action, keys: chord.title)
        }
    }

    private func dispatchShortcut(_ shortcut: KeyboardShortcut, for key: KPBKey, keys: String) {
        let action: RemoteAction? = shortcut == .returnKey ? .returnKey : nil
        guard shortcut.isReturn else {
            reportAction(shortcut.perform(), action: action, keys: keys)
            return
        }
        if confirmsKeyReleases {
            guard reportedHeldKeys.contains(key), pendingReturns[key] == nil else { return }
        }
        guard let focus = DesktopInput.captureReturnFocus() else {
            reportAction(AXIsProcessTrusted() ? "无法确认窗口或输入焦点，请重新按 \(keys)" : "请授权 Mac 辅助功能", keys: keys)
            return
        }
        if confirmsKeyReleases {
            pendingReturns[key] = PendingReturn(shortcut: shortcut, focus: focus, keys: keys)
        } else {
            reportAction(shortcut.perform(), action: action, keys: keys)
        }
    }

    private func confirmRelease(of key: KPBKey) {
        guard reportedHeldKeys.contains(key) else { return }
        defer { refreshHeldFeedback() }
        if backspaceRepeat?.target.includes(key) == true { backspaceRepeat = nil }
        if directionRepeat?.chord.key == key || directionRepeat?.chord.modifier == key { directionRepeat = nil }
        if selectionButtons.contains(key) {
            let shouldClick = key == .a && selectionChordActive && selectionDrag == nil
            endSelectionDrag()
            selectionButtons.remove(key)
            if shouldClick && inputPermitted(verifyWindow: true) && !awaitingKeyRelease { performTap(for: .a) }
            return
        }
        guard inputPermitted(verifyWindow: true), !awaitingKeyRelease else { return }
        if let pending = pendingReturns.removeValue(forKey: key), !recording {
            let result = pending.focus.isCurrent() ? pending.shortcut.perform() : "窗口或输入焦点已变化，请重新按 \(pending.keys)"
            reportAction(result, action: pending.shortcut == .returnKey ? .returnKey : nil, keys: pending.keys)
        } else if let chord = heldChords[key], chord.action == .missionControl, pendingMissionControl, !recording {
            pendingMissionControl = false
            showMissionControl(keys: chord.title)
        }
    }

    private func updateHeldInput(_ keys: Set<KPBKey>) {
        defer { refreshHeldFeedback() }
        let newlyPressed = keys.subtracting(reportedHeldKeys)
        if let repetition = directionRepeat,
           !keys.contains(repetition.chord.key) || !keys.contains(repetition.chord.modifier) ||
           (!newlyPressed.isEmpty && !newlyPressed.contains(repetition.chord.key)) {
            directionRepeat = nil
        }
        if let backspace = backspaceRepeat, !backspace.target.isHeld(in: keys) || !newlyPressed.isEmpty { backspaceRepeat = nil }
        reportedHeldKeys = keys
        if keys.isEmpty { awaitingKeyRelease = false }
        guard inputPermitted(verifyWindow: !newlyPressed.isEmpty, quiet: keys.isEmpty), !awaitingKeyRelease else { return }
        guard !keys.isEmpty else { stopHeldInput(); return }

        heldChords = heldChords.filter { keys.contains($0.key) }
        pendingReturns = pendingReturns.filter { keys.contains($0.key) }
        dispatchedChords.formIntersection(keys)
        if confirmsKeyReleases && canBackspace {
            for chord in allChords where newlyPressed.contains(chord.key) && keys.contains(chord.modifier) && chordEnabled(chord) {
                heldChords[chord.key] = chord
            }
        }

        lastHeldReport = ProcessInfo.processInfo.systemUptime
        let previousSelectionDirections = selectionDirections
        let selectingKeys = updateSelectionInput(keys, newlyPressed: newlyPressed)
        let consumed = selectingKeys.union(heldChords.keys)
        let previousMouseKeys = mouseHeldKeys
        mouseHeldKeys.formIntersection(keys)
        mouseHeldKeys.subtract(consumed)
        let moving = newlyPressed.subtracting(consumed).filter { action(for: $0).mouseDirection != nil }
        if !recording && !moving.isEmpty {
            if AXIsProcessTrusted() {
                mouseHeldKeys.formUnion(moving)
            } else {
                setStatus("请授权 Mac 辅助功能", kind: .inputPaused)
            }
        }

        if heldInputTimer == nil {
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + MouseControl.stepInterval,
                           repeating: MouseControl.stepInterval, leeway: .milliseconds(2))
            timer.setEventHandler { [weak self] in self?.tickHeldInput() }
            heldInputTimer = timer
            timer.resume()
            tickHeldInput()
        } else if mouseHeldKeys != previousMouseKeys || selectionDirections != previousSelectionDirections {
            stepPointer(at: lastHeldReport)
        }
    }

    private func updateSelectionInput(_ keys: Set<KPBKey>, newlyPressed: Set<KPBKey>) -> Set<KPBKey> {
        selectionButtons.formIntersection(keys)
        let modifiers = Self.selectionModifiers
        guard usesSelectionDrag, !recording, keys.isSuperset(of: modifiers),
              heldChords[.a] == nil,
              !keys.contains(.start), !keys.contains(where: { action(for: $0) == .modifier }),
              selectionChordActive || !newlyPressed.isDisjoint(with: modifiers) else {
            endSelectionDrag()
            return []
        }
        if !selectionChordActive {
            selectionChordActive = true
            selectionButtons.formUnion(modifiers)
            pointerMotion.reset()
        }
        let directions = keys.filter { $0 != voiceKey && $0.dpadDirection != nil }
        selectionDirections = Set(directions.compactMap(\.dpadDirection))
        return directions
    }

    private func tickHeldInput() {
        defer { refreshHeldFeedback() }
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastHeldReport >= 0.75 {
            // A delayed repeat must not restart movement until the key is pressed again.
            updateKeyPreview { $0.reportLegacyHeld([]) }
            stopHeldInput()
            return
        }
                guard inputPermitted() else { return }
        stepPointer(at: now)
        if var repetition = directionRepeat, now >= repetition.next {
            if reportedHeldKeys.contains(repetition.chord.key), reportedHeldKeys.contains(repetition.chord.modifier),
               canBackspace, AXIsProcessTrusted() {
                let result = repetition.chord.action.perform()
                if result == repetition.chord.action.title {
                    repetition.next = now + max(0.02, NSEvent.keyRepeatInterval)
                    directionRepeat = repetition
                } else {
                    directionRepeat = nil
                    setStatus(result, kind: .inputPaused)
                }
            } else {
                directionRepeat = nil
            }
        }
        if let backspace = backspaceRepeat, now >= backspace.next {
            if canBackspace, AXIsProcessTrusted(), backspace.target.isHeld(in: reportedHeldKeys), backspace.focus.isCurrent() {
                let result = backspace.action.perform()
                if result == backspace.action.title {
                    backspaceRepeat?.next = now + max(0.02, NSEvent.keyRepeatInterval)
                    backspaceRepeat?.isRepeating = true
                } else {
                    backspaceRepeat = nil
                    setStatus(result, kind: .inputPaused)
                }
            } else {
                backspaceRepeat = nil
            }
        }
    }

    private func stepPointer(at now: TimeInterval) {
                let directions = selectionChordActive ? selectionDirections : Set(mouseHeldKeys.compactMap { action(for: $0).mouseDirection })
        guard let distance = pointerMotion.distance(for: directions, at: now, zoom: viewportZoom) else { return }
        if selectionChordActive {
            if selectionDrag == nil && !AXIsProcessTrusted() {
                suspendHeldInput()
                setStatus("请授权 Mac 辅助功能", kind: .inputPaused)
                return
            }
            if MouseControl.drag(directions, distance: distance, within: screen.selectionBounds, active: &selectionDrag) {
                screen.notePointerInput()
            }
        } else if MouseControl.move(directions, distance: distance, within: screen.pointerBounds) {
            screen.notePointerInput()
        }
    }

    private func inputPermitted(verifyWindow: Bool = false, voiceRequest: Bool = false, quiet: Bool = false) -> Bool {
        guard let reason = screen.inputBlockReason(verifyWindow: verifyWindow) else {
            inputBlockMessage = nil
            return true
        }
        suspendHeldInput()
        if recording {
            finishVoice(reason, stopCapture: true)
        } else if voiceRequest {
            setStatus(reason, kind: .stopCapture)
        }
        if !quiet && inputBlockMessage != reason {
            inputBlockMessage = reason
            setStatus(reason, kind: .inputPaused)
        }
        return false
    }

    private func suspendHeldInput() {
        cancelVoiceReturn()
        if !reportedHeldKeys.isEmpty { awaitingKeyRelease = true }
        stopHeldInput()
    }

    private func endSelectionDrag() {
        guard selectionChordActive else { return }
        selectionDrag?.finish()
        selectionDrag = nil
        selectionDirections.removeAll()
        selectionChordActive = false
        pointerMotion.reset()
    }

    private func stopHeldInput() {
        heldInputTimer?.cancel()
        heldInputTimer = nil
        mouseHeldKeys.removeAll()
        pointerMotion.reset()
        backspaceRepeat = nil
        directionRepeat = nil
        endSelectionDrag()
        selectionButtons.removeAll()
        heldChords.removeAll()
        dispatchedChords.removeAll()
        pendingReturns.removeAll()
        pendingMissionControl = false
        refreshHeldFeedback()
    }

    private func clearHeldInput() {
        cancelVoiceReturn()
        reportedHeldKeys.removeAll()
        awaitingKeyRelease = false
        inputBlockMessage = nil
        stopHeldInput()
    }

    private func startVoice() {
        guard let device = selectedDevice else { setStatus("请先在 Mac 选择虚拟麦克风", kind: .stopCapture); return }
        guard voice.start(device: device, tool: voiceTool, accessibilityTrusted: AXIsProcessTrusted(),
                          settingUpBlackHole: settingUpBlackHole, shortTapToSend: voiceTapToSend) else { return }
        mouseHeldKeys.removeAll()
        directionRepeat = nil
        endSelectionDrag()
        refreshHeldFeedback()
        pendingReturns.removeAll()
    }

    private func finishVoice(_ status: String, stopCapture: Bool = false, waitForTranscription: Bool = false) {
        voice.finish(status, stopCapture: stopCapture, waitForTranscription: waitForTranscription)
    }

    private static func encodeCode(_ secret: Data) -> String { secret.map { String(format: "%02X", $0) }.joined() }

    private static func decodeCode(_ code: String) -> Data? {
        let bytes = Array(code.utf8)
        guard bytes.count == 32 else { return nil }
        var result = Data()
        for index in stride(from: 0, to: bytes.count, by: 2) {
            guard let value = UInt8(String(decoding: bytes[index..<index + 2], as: UTF8.self), radix: 16) else { return nil }
            result.append(value)
        }
        return result
    }

    private static func networkAddresses() -> String {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return "" }
        defer { freeifaddrs(first) }
        var addresses: [String] = []
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let interface = current.pointee
            pointer = interface.ifa_next
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  interface.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  interface.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                addresses.append(String(cString: host))
            }
        }
        return addresses.joined(separator: "  /  ")
    }
}
