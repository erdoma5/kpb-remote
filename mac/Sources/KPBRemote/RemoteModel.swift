import AppKit
import ApplicationServices
import Carbon
import Foundation
import Network

enum KPBKey: UInt8, CaseIterable, Identifiable {
    case up = 1, down, left, right, a, b, x, y, l1, r1, l2, r2
    case start, select, aya, custom1, custom2, equal, volumeDown, volumeUp, power

    var id: UInt8 { rawValue }

    var systemReserved: Bool { [.aya, .equal, .volumeDown, .volumeUp, .power].contains(self) }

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

enum RemoteAction: String, CaseIterable, Identifiable {
    case none, voice, codex, up, down, left, right, pageUp, pageDown, escape, copy, paste
    case backspace, undo, tab
    case mouseUp, mouseDown, mouseLeft, mouseRight, mouseLeftClick, mouseRightClick
    case focusInput = "codexComposer"
    case previousApp, nextApp, previousDisplay, nextDisplay, modifier, keyGuide, streamControls
    case returnKey, missionControl, previousChat, nextChat
    case agentPageUp = "codexPageUp", agentPageDown = "codexPageDown"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "未分配"
        case .voice: return "按住说话"
        case .codex: return "打开 Codex"
        case .up: return "方向键 ↑"
        case .down: return "方向键 ↓"
        case .left: return "方向键 ←"
        case .right: return "方向键 →"
        case .pageUp: return "向上翻页"
        case .pageDown: return "向下翻页"
        case .escape: return "Esc"
        case .backspace: return "退格 ⌫"
        case .undo: return "撤销 ⌘Z"
        case .tab: return "Tab ⇥"
        case .copy: return "复制 ⌘C"
        case .paste: return "粘贴 ⌘V"
        case .mouseUp: return "鼠标向上移动 ↑"
        case .mouseDown: return "鼠标向下移动 ↓"
        case .mouseLeft: return "鼠标向左移动 ←"
        case .mouseRight: return "鼠标向右移动 →"
        case .mouseLeftClick: return "鼠标左键点击"
        case .mouseRightClick: return "鼠标右键点击"
        case .focusInput: return "聚焦当前输入框"
        case .previousApp: return "向左切应用 ⌘⇧Tab"
        case .nextApp: return "向右切应用 ⌘Tab"
        case .previousDisplay: return "上一块显示器"
        case .nextDisplay: return "下一块显示器"
        case .modifier: return "按住使用组合键"
        case .keyGuide: return "显示掌机键位提示"
        case .streamControls: return "显示远程桌面菜单"
        case .returnKey: return "回车 ⏎"
        case .missionControl: return "窗口总览（调度中心）"
        case .previousChat: return "上一个对话或标签"
        case .nextChat: return "下一个对话或标签"
        case .agentPageUp: return "向上翻页"
        case .agentPageDown: return "向下翻页"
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
        case .undo: "撤销"
        case .tab: "Tab"
        case .returnKey: "回车"
        case .mouseLeftClick: "左键点击"
        case .mouseRightClick: "右键点击"
        case .previousDisplay: "上一屏"
        case .nextDisplay: "下一屏"
        case .missionControl: "窗口总览"
        case .previousApp, .nextApp: "切换应用"
        default: title
        }
    }

    var isMouseAction: Bool { mouseDirection != nil || self == .mouseLeftClick || self == .mouseRightClick }

    var switchBackwards: Bool? {
        switch self {
        case .previousApp: return true
        case .nextApp: return false
        default: return nil
        }
    }

    var chordOnly: Bool { [.returnKey, .previousChat, .nextChat, .agentPageUp, .agentPageDown].contains(self) }

    func perform() -> String {
        if self == .codex {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex") else {
                return "Mac 找不到 Codex 桌面 App"
            }
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
            return title
        }
        let keyCode: Int
        let flags: CGEventFlags
        switch self {
        case .up: keyCode = kVK_UpArrow; flags = []
        case .down: keyCode = kVK_DownArrow; flags = []
        case .left: keyCode = kVK_LeftArrow; flags = []
        case .right: keyCode = kVK_RightArrow; flags = []
        case .pageUp: keyCode = kVK_PageUp; flags = []
        case .pageDown: keyCode = kVK_PageDown; flags = []
        case .escape: keyCode = kVK_Escape; flags = []
        case .backspace: keyCode = kVK_Delete; flags = []
        case .undo: keyCode = kVK_ANSI_Z; flags = .maskCommand
        case .tab: keyCode = kVK_Tab; flags = []
        case .copy: keyCode = kVK_ANSI_C; flags = .maskCommand
        case .paste: keyCode = kVK_ANSI_V; flags = .maskCommand
        case .mouseLeftClick, .mouseRightClick:
            guard AXIsProcessTrusted() else { return "请授权 Mac 辅助功能" }
            return MouseControl.click(self == .mouseRightClick ? .right : .left) ? title : "无法点击鼠标"
        case .previousChat, .nextChat, .agentPageUp, .agentPageDown: return AgentControl.navigate(self)
        case .mouseUp, .mouseDown, .mouseLeft, .mouseRight: return "按住移动鼠标需要新版 KPB App"
        case .none, .voice, .codex, .focusInput, .previousApp, .nextApp, .previousDisplay, .nextDisplay, .modifier, .keyGuide, .streamControls, .returnKey, .missionControl:
            return title
        }
        guard AXIsProcessTrusted(), keyTap(keyCode, flags: flags) else { return "请授权 Mac 辅助功能" }
        return title
    }
}

struct KPBChord: Identifiable {
    let modifier: KPBKey
    let key: KPBKey
    let action: RemoteAction

    var id: KPBKey { key }
    var title: String { "\(modifier.title) + \(key.title)" }

    static let layout: [KPBChord] = [
        .init(modifier: .select, key: .a, action: .returnKey),
        .init(modifier: .select, key: .b, action: .mouseRightClick),
        .init(modifier: .select, key: .x, action: .copy),
        .init(modifier: .select, key: .y, action: .paste),
        .init(modifier: .select, key: .start, action: .missionControl),
        .init(modifier: .start, key: .left, action: .previousChat),
        .init(modifier: .start, key: .right, action: .nextChat),
        .init(modifier: .start, key: .up, action: .agentPageUp),
        .init(modifier: .start, key: .down, action: .agentPageDown)
    ]

    static let recommended: [KPBKey: RemoteAction] = [
        .up: .mouseUp, .down: .mouseDown, .left: .mouseLeft, .right: .mouseRight,
        .a: .mouseLeftClick, .b: .escape, .x: .undo, .y: .backspace,
        .l1: .tab, .l2: .previousDisplay, .r2: .nextDisplay,
        .select: .modifier, .start: .streamControls
    ]
}

func keyTap(_ code: Int, flags: CGEventFlags = [], pid: pid_t? = nil) -> Bool {
    guard postKey(code, down: true, flags: flags, pid: pid) else { return false }
    return postKey(code, down: false, flags: flags, pid: pid)
}

func postKey(_ code: Int, down: Bool, flags: CGEventFlags = [], pid: pid_t? = nil) -> Bool {
    guard let source = CGEventSource(stateID: .hidSystemState),
          let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down) else { return false }
    event.flags = flags
    if let pid { event.postToPid(pid) }
    else { event.post(tap: .cghidEventTap) }
    return true
}

final class RemoteModel: ObservableObject {
    static let selectionShortcut = "A + B + 方向键"
    private static let selectionModifiers: Set<KPBKey> = [.a, .b]

    private struct AScrollPress {
        let startedAt: TimeInterval
        let canScroll: Bool
        var usedDirections = false
    }

    private struct BackspaceRepeat {
        let key: KPBKey
        let focus: DesktopInput.ReturnTarget
        var next: TimeInterval
        var isRepeating = false
    }

    private struct ActionFeedback: Equatable {
        let title: String
        let keys: String
    }

    private enum R1Press {
        case returnTo(DesktopInput.ReturnTarget, deadline: TimeInterval)
        case blocked(String)
    }

    let screen = ScreenBroadcast()
    @Published private(set) var connected = false
    @Published private(set) var listening = false
    @Published private(set) var message = "正在启动…"
    @Published private(set) var addresses = ""
    @Published private(set) var pairingCode: String
    @Published private(set) var devices: [AudioDevice] = []
    @Published private(set) var voiceKey: KPBKey
    @Published private(set) var bindings: [KPBKey: RemoteAction] = [:]
    @Published private(set) var lastKey: KPBKey?
    @Published private(set) var previewHeldKey: KPBKey?
    @Published private(set) var previewHeldKeys: Set<KPBKey> = []
    @Published private(set) var previewPulse: KeyPreviewPulse?
    @Published private(set) var recording = false
    @Published private(set) var testingAudio = false
    @Published private(set) var settingUpBlackHole = false
    @Published private(set) var weTypeAvailable = false
    @Published var aScrollEnabled: Bool {
        didSet {
            defaults.set(aScrollEnabled, forKey: "aScrollEnabled")
            cancelAScroll()
        }
    }
    @Published var audioDeviceID: String {
        didSet { defaults.set(audioDeviceID, forKey: "audioDeviceID") }
    }
    @Published var voiceTool: VoiceTool {
        didSet { defaults.set(voiceTool.rawValue, forKey: "voiceTool") }
    }

    private let defaults = UserDefaults.standard
    private let bonjourID: String
    private let server = RemoteServer()
    private let audio = AudioBridge()
    private let appSwitcher = AppSwitcher()
    private let composerShortcuts = ComposerShortcuts()
    private var secret: Data
    private var session: UUID?
    private var voiceRouting: VoiceRouting?
    private var heldVoiceKey = false
    private var pendingVoiceAudio = Data()
    private var testID: UUID?
    private var draining = false
    private var voiceKeyWasReleased = false
    private var watchdog: Timer?
    private var started = Date.distantPast
    private var lastAudio = Date.distantPast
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
    private var aScrollPress: AScrollPress?
    private var backspaceRepeat: BackspaceRepeat?
    private var scrollDirections: Set<MouseDirection> = []
    private var selectionButtons: Set<KPBKey> = []
    private var selectionChordActive = false
    private var selectionDirections: Set<MouseDirection> = []
    private var selectionDrag: MouseControl.LeftDrag?
    private var pendingEscape = false
    private var heldFeedback: ActionFeedback?
    private var heldChords: [KPBKey: KPBChord] = [:]
    private var dispatchedChords: Set<KPBKey> = []
    private var pendingReturn: DesktopInput.ReturnTarget?
    private var pendingR1Press: R1Press?
    private var pendingMissionControl = false
    private var confirmedShoulderReleases: Set<KPBKey> = []
    private var awaitingKeyRelease = false
    private var inputBlockMessage: String?

    init() {
        let identity = UserDefaults.standard.string(forKey: "bonjourID") ?? UUID().uuidString
        bonjourID = identity
        let stored = defaults.string(forKey: "pairingCode").flatMap(Self.decodeCode)
        let secret = stored ?? Wire.secret()
        self.secret = secret
        pairingCode = Self.encodeCode(secret)
        voiceKey = KPBKey(rawValue: UInt8(clamping: defaults.integer(forKey: "voiceKey"))) ?? .r1
        aScrollEnabled = defaults.object(forKey: "aScrollEnabled") as? Bool ?? true
        audioDeviceID = defaults.string(forKey: "audioDeviceID") ?? ""
        voiceTool = defaults.string(forKey: "voiceTool").flatMap(VoiceTool.init(rawValue:)) ?? .weType
        bindings = KPBChord.recommended
        let previousDefaults: [KPBKey: RemoteAction] = [.a: .codex, .up: .up, .down: .down, .left: .left, .right: .right]
        let migrating = !defaults.bool(forKey: "usesRecommendedLayout")
        let migratingBackspace = !defaults.bool(forKey: "usesBackspaceLayout")
        let migratingUndo = !defaults.bool(forKey: "usesUndoLayout")
        let migratingDisplays = !defaults.bool(forKey: "usesDisplayShortcutLayout")
        let migratingStart = !defaults.bool(forKey: "usesStartMenuLayout")
        let migratingOverview = !defaults.bool(forKey: "usesWindowOverviewLayout")
        let migratingXY = !defaults.bool(forKey: "usesSwappedXYLayout")
        let previousOverviewBindings: [KPBKey: RemoteAction] = [
            .l1: .focusInput, .l2: .previousApp, .r2: .nextApp,
            .custom1: .previousDisplay, .custom2: .nextDisplay
        ]
        let storedBindings = defaults.dictionary(forKey: "bindings") as? [String: String] ?? [:]
        for (id, value) in storedBindings {
            let action: RemoteAction? = value == "cancelOrStop" ? .escape : RemoteAction(rawValue: value)
            guard let raw = UInt8(id), let key = KPBKey(rawValue: raw), !key.systemReserved,
                  let action, action != .voice, !action.chordOnly
            else { continue }
            if migratingBackspace, key == .x, action == .copy { continue }
            if migratingUndo, key == .y, action == .paste { continue }
            if migratingDisplays && ((key == .custom1 && action == .keyGuide) ||
                                     (key == .custom2 && action == .streamControls)) { continue }
            if migratingStart && key == .start && action == .modifier { continue }
            if migratingOverview && action == previousOverviewBindings[key] { continue }
            if migratingXY && ((key == .x && action == .backspace) || (key == .y && action == .undo)) { continue }
            if !migrating || action != previousDefaults[key] { bindings[key] = action }
        }
        if voiceKey.systemReserved { voiceKey = .r1 }
        if migrating || migratingBackspace || migratingUndo || migratingDisplays || migratingStart || migratingOverview || migratingXY ||
            storedBindings.values.contains("cancelOrStop") { saveLayout() }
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
                self.setStatus("已连接，语音键 \(self.voiceKey.title)")
            } else {
                self.confirmsKeyReleases = false
                self.supportsScreenViewport = false
                self.prefersDetailedVideo = false
                self.clearHeldInput()
                self.screen.stop("KPB 已断开")
                self.finishVoice("KPB 已断开")
                self.message = "KPB 已断开"
            }
        }
        server.onPacket = { [weak self] in self?.receive($0) }
        screen.send = { [weak self] type, payload in self?.server.send(type, payload) }
        screen.onControlInvalidated = { [weak self] in
            self?.viewportZoom = 1
            self?.suspendHeldInput()
            self?.finishVoice("串流已结束或画面来源正在切换，录音已结束", stopCapture: true)
        }
        appSwitcher.onCommit = { [weak self] previousPID in self?.screen.followAppSwitch(from: previousPID) }
        willTerminate = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.clearHeldInput()
            self?.screen.stop()
            self?.finishVoice("已关闭")
        }
        willSleep = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.clearHeldInput()
            self?.screen.stop("Mac 将进入睡眠", notify: true)
            self?.finishVoice("Mac 将进入睡眠", stopCapture: true)
        }
        refreshDevices()
        restartServer()
    }

    func action(for key: KPBKey) -> RemoteAction {
        if key.systemReserved { return .none }
        if key == voiceKey { return .voice }
        return bindings[key] ?? .none
    }

    func setAction(_ action: RemoteAction, for key: KPBKey) {
        guard !key.systemReserved, !recording, !action.chordOnly,
              action != .modifier || key == .select || key == .start else { return }
        if key == voiceKey && action != .voice { return }
        stopHeldInput()
        composerShortcuts.cancel()
        appSwitcher.finish(cancel: true)
        if action == .voice {
            voiceKey = key
        } else {
            bindings[key] = action
        }
        saveLayout()
        sendConfiguration()
    }

    func restoreRecommendedLayout() {
        guard !recording else { return }
        stopHeldInput()
        composerShortcuts.cancel()
        appSwitcher.finish(cancel: true)
        voiceKey = .r1
        bindings = KPBChord.recommended
        aScrollEnabled = true
        saveLayout()
        sendConfiguration()
    }

    private func saveLayout() {
        defaults.set(Int(voiceKey.rawValue), forKey: "voiceKey")
        defaults.set(Dictionary(uniqueKeysWithValues: bindings.map { (String($0.key.rawValue), $0.value.rawValue) }), forKey: "bindings")
        defaults.set(true, forKey: "usesRecommendedLayout")
        defaults.set(true, forKey: "usesBackspaceLayout")
        defaults.set(true, forKey: "usesUndoLayout")
        defaults.set(true, forKey: "usesDisplayShortcutLayout")
        defaults.set(true, forKey: "usesStartMenuLayout")
        defaults.set(true, forKey: "usesWindowOverviewLayout")
        defaults.set(true, forKey: "usesSwappedXYLayout")
    }

    func chords(for key: KPBKey) -> [KPBChord] {
        KPBChord.layout.filter { ($0.key == key || $0.modifier == key) && chordEnabled($0) }
    }

    private func chordEnabled(_ chord: KPBChord) -> Bool {
        action(for: chord.modifier) == .modifier && action(for: chord.key) != .voice
    }

    var canUseAScroll: Bool { voiceKey != .a && action(for: .a).mouseDirection == nil }
    var canUseSelectionDrag: Bool { action(for: .a) == .mouseLeftClick && action(for: .b) == .escape }

    func actionTitle(for key: KPBKey) -> String {
        key == .r1 && voiceKey == .r1 ? "长按说话 · 轻点回车" : action(for: key).title
    }

    private var usesAScroll: Bool { confirmsKeyReleases && aScrollEnabled && canUseAScroll }
    private var usesSelectionDrag: Bool { confirmsKeyReleases && canUseSelectionDrag }

    func refreshDevices() {
        devices = AudioDevice.loopbacks()
        weTypeAvailable = VoiceRouting.weTypeInstalled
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

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(options) {
            message = "辅助功能已授权"
        } else {
            message = "请在系统设置 → 隐私与安全性 → 辅助功能允许 KPB Remote"
        }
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
        if appSwitcher.isActive {
            next = nil
        } else if selectionDrag != nil {
            next = ActionFeedback(title: "拖选中", keys: Self.selectionShortcut)
        } else if selectionChordActive {
            next = ActionFeedback(title: "准备拖选", keys: "A + B")
        } else if !scrollDirections.isEmpty {
            next = ActionFeedback(title: "滚动中", keys: "A + 方向键")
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
            lastKey = key
            if type == Wire.voiceStart {
                pendingR1Press = nil
                guard key == voiceKey else { sendConfiguration(); setStatus("语音键已改为 \(voiceKey.title)", kind: .stopCapture); return }
                guard inputPermitted(verifyWindow: true, voiceRequest: true) else { return }
                guard !awaitingKeyRelease else { setStatus("请先松开已按住的键，再开始录音", kind: .stopCapture); return }
                appSwitcher.finish(cancel: true)
                startVoice()
                if recording && !draining { previewHeldKey = key }
            } else {
                noteComposerInput(key)
                let action = action(for: key)
                if (action == .keyGuide || action == .streamControls), heldChords[key] == nil {
                    performTap(for: key)
                    return
                }
                guard inputPermitted(verifyWindow: true), !awaitingKeyRelease else { return }
                if !previewHeldKeys.contains(key) { previewPulse = KeyPreviewPulse(key: key) }
                if let chord = heldChords[key] {
                    guard dispatchedChords.insert(key).inserted,
                          !recording || (chord.action == .copy && canBackspace) else { return }
                    appSwitcher.finish(cancel: true)
                    performChord(chord)
                    return
                }
                if selectionButtons.contains(key) { return }
                if key == .a && (usesAScroll || usesSelectionDrag) && reportedHeldKeys.contains(.a) { return }
                if key == .b && usesSelectionDrag && reportedHeldKeys.contains(.b) && !appSwitcher.isActive && !recording {
                    // B can still become part of a drag until its release is confirmed.
                    pendingEscape = true
                    return
                }
                if key.dpadDirection != nil && (selectionChordActive || (usesAScroll && aScrollPress != nil)) { return }
                performTap(for: key)
            }
        case Wire.voiceKeyDown, Wire.voiceKeyTap:
            let pendingPress = pendingR1Press
            pendingR1Press = nil
            guard packet.count == 2, packet.last == KPBKey.r1.rawValue, voiceKey == .r1,
                  !appSwitcher.isActive, inputPermitted(verifyWindow: true), !awaitingKeyRelease else { return }
            lastKey = .r1
            if type == Wire.voiceKeyDown {
                composerShortcuts.cancel()
                backspaceRepeat = nil
                refreshHeldFeedback()
                pendingR1Press = prepareR1Press()
            } else {
                previewPulse = KeyPreviewPulse(key: .r1)
                completeR1Tap(pendingPress)
            }
        case Wire.heldKeys:
            guard packet.count <= KPBKey.allCases.count else { return }
            let keys = packet.dropFirst().compactMap(KPBKey.init(rawValue:))
            guard keys.count == packet.count - 1, !keys.contains(.power) else { return }
            updateHeldInput(Set(keys.filter { !$0.systemReserved }))
        case Wire.keyRelease:
            if packet.count == 1 {
                confirmsKeyReleases = true
            } else if packet.count == 2, confirmsKeyReleases, let key = KPBKey(rawValue: packet[packet.startIndex + 1]) {
                confirmRelease(of: key)
            }
        case Wire.audio:
            guard recording, !draining, (2...4080).contains(packet.count), inputPermitted() else { return }
            let payload = packet.dropFirst()
            guard payload.count.isMultiple(of: 2) else { return }
            lastAudio = Date()
            if !heldVoiceKey {
                if pendingVoiceAudio.count + payload.count <= 32_000 { pendingVoiceAudio.append(contentsOf: payload) }
            } else if !audio.enqueuePCM(Data(payload)) {
                finishVoice("音频输出中断，请检查回环设备", stopCapture: true)
            }
        case Wire.voiceStop:
            if packet.count == 1, inputPermitted(verifyWindow: true) {
                voiceKeyWasReleased = true
                previewHeldKey = nil
                drainVoice()
            }
        case Wire.voiceReleased:
            if packet.count == 1, recording { voiceKeyWasReleased = true }
        case Wire.voiceCancel:
            if packet.count == 1 {
                composerShortcuts.cancel()
                pendingR1Press = nil
                finishVoice("本次录音已结束")
            }
        case Wire.screenOffer:
            if let offer = String(bytes: packet.dropFirst(), encoding: .utf8) {
                screen.acceptOffer(offer, usesViewport: supportsScreenViewport, detailed: prefersDetailedVideo)
            }
        case Wire.screenStop:
            if packet.count == 1 {
                screen.stop("KPB 已停止观看")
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

    private var voiceReturnBlock: String? {
        guard recording else { return nil }
        return voiceKeyWasReleased ? "转写中，完成后再点 R1" : "录音中，结束后再点 R1"
    }

    private func prepareR1Press() -> R1Press {
        if let reason = voiceReturnBlock { return .blocked(reason) }
        guard AXIsProcessTrusted() else { return .blocked("请授权 Mac 辅助功能") }
        guard let target = DesktopInput.captureReturnTarget(timeout: 0.08) else {
            return .blocked("无法确认当前焦点")
        }
        return .returnTo(target, deadline: ProcessInfo.processInfo.systemUptime + 1)
    }

    private func completeR1Tap(_ press: R1Press?) {
        let result: String
        switch press {
        case .blocked(let reason):
            result = reason
        case .returnTo(let target, let deadline) where ProcessInfo.processInfo.systemUptime <= deadline:
            result = voiceReturnBlock ?? DesktopInput.returnKey(in: target, shortcut: KPBKey.r1.title)
        default:
            result = voiceReturnBlock ?? "回车已取消，请重新点按 R1"
        }
        reportAction(result, action: .returnKey, keys: KPBKey.r1.title)
    }

    private func receiveTouchClick(_ payload: Data.SubSequence) {
        guard payload.count == 8, !appSwitcher.isActive, selectionDrag == nil,
              inputPermitted(verifyWindow: true), !awaitingKeyRelease else { return }
        let bytes = Array(payload)
        let token = bytes.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let x = UInt16(bytes[4]) << 8 | UInt16(bytes[5])
        let y = UInt16(bytes[6]) << 8 | UInt16(bytes[7])
        guard let position = screen.touchPosition(token: token, x: x, y: y) else { return }
        composerShortcuts.cancel()
        pendingR1Press = nil
        guard !recording else { return }
        guard AXIsProcessTrusted() else { setStatus("请授权 Mac 辅助功能", kind: .inputPaused); return }
        pendingReturn = nil
        if !MouseControl.click(.left, at: position) { setStatus("无法发送触屏单击", kind: .inputPaused) }
    }

    private func noteComposerInput(_ key: KPBKey) {
        pendingR1Press = nil
        if key != .l1 || action(for: key) != .focusInput { composerShortcuts.cancel() }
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
        screen.cancelAppFollow()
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

    private var canBackspace: Bool { !recording || (draining && !heldVoiceKey) }

    private func performTap(for key: KPBKey) {
        let action = action(for: key)
        guard key != voiceKey, !recording || (action == .backspace && canBackspace) else { return }
        if action != .none && action != .modifier { endSelectionDrag() }
        if let backwards = action.switchBackwards {
            screen.cancelAppFollow()
            if !appSwitcher.step(key, backwards: backwards, held: reportedHeldKeys.contains(key)) {
                appSwitcher.finish(cancel: true)
                reportAction("无法切换应用，请检查辅助功能", keys: key.title)
            } else {
                showAction(action.feedbackTitle, keys: key.title)
            }
            return
        }
        if appSwitcher.isActive && action == .escape {
            appSwitcher.finish(cancel: true)
            reportAction("已取消应用切换", keys: key.title)
            return
        }
        if action == .modifier { showAction("组合键", keys: key.title); return }
        guard action != .none else { return }
        appSwitcher.finish()
        switch action {
        case .focusInput:
            let result = composerShortcuts.focusOrAcceptPrediction(allowPrediction: key == .l1)
            reportAction(result ?? "没有可聚焦的输入框", keys: key.title)
        case .backspace:
            let focus = reportedHeldKeys.contains(key) ? DesktopInput.captureReturnTarget() : nil
            let result = action.perform()
            reportAction(result, action: action, keys: key.title)
            if let focus, result == action.title {
                backspaceRepeat = BackspaceRepeat(key: key, focus: focus,
                                                  next: ProcessInfo.processInfo.systemUptime + 0.42)
            }
        case .keyGuide:
            let keys: [KPBKey] = [.up, .down, .left, .right, .a, .b, .x, .y, .l1, .r1, .l2, .r2, .custom1, .custom2]
            let actions = keys.map { "\($0.title) · \(self.actionTitle(for: $0))" }
            let chords = KPBChord.layout.filter(chordEnabled).map { "\($0.title) · \($0.action.title)" }
            let scroll = aScrollEnabled && canUseAScroll ? ["A + 方向键 · 滚动指针所在区域"] : []
            let selection = canUseSelectionDrag ? ["\(Self.selectionShortcut) · 拖选文字"] : []
            showAction("键位提示", keys: key.title)
            server.send(Wire.deviceAction, Data([Wire.DeviceAction.keyGuide.rawValue]) + Data((actions + scroll + selection + chords).joined(separator: "\n").utf8))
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
        switch chord.action {
        case .returnKey:
            pendingReturn = DesktopInput.captureReturnTarget()
        case .missionControl:
            pendingMissionControl = true
        default:
            reportAction(chord.action.perform(), action: chord.action, keys: chord.title)
        }
    }

    private func confirmRelease(of key: KPBKey) {
        guard reportedHeldKeys.contains(key) else { return }
        defer { refreshHeldFeedback() }
        if backspaceRepeat?.key == key { backspaceRepeat = nil }
        if selectionButtons.contains(key) {
            endSelectionDrag()
            return
        }
        guard inputPermitted(verifyWindow: true), !awaitingKeyRelease else { return }
        if action(for: key).switchBackwards != nil { confirmedShoulderReleases.insert(key) }
        if let chord = heldChords[key] {
            if chord.action == .returnKey, !recording {
                let target = reportedHeldKeys.contains(chord.modifier) ? pendingReturn : nil
                let result = target.map { DesktopInput.returnKey(in: $0, shortcut: chord.title) } ?? "回车已取消"
                pendingReturn = nil
                reportAction(result, action: chord.action, keys: chord.title)
            } else if chord.action == .missionControl, pendingMissionControl,
                      reportedHeldKeys.contains(chord.modifier), !recording {
                pendingMissionControl = false
                showMissionControl(keys: chord.title)
            }
        } else if key == .a {
            releaseAScroll()
        } else if key == .b, pendingEscape {
            pendingEscape = false
            performTap(for: .b)
        }
        if key == .select {
            pendingReturn = nil
            pendingMissionControl = false
        }
    }

    private func updateHeldInput(_ keys: Set<KPBKey>) {
        defer { refreshHeldFeedback() }
        let newlyPressed = keys.subtracting(reportedHeldKeys)
        let released = reportedHeldKeys.subtracting(keys)
        for key in newlyPressed { noteComposerInput(key) }
        if let backspace = backspaceRepeat, !keys.contains(backspace.key) || !newlyPressed.isEmpty { backspaceRepeat = nil }
        let cancelledSwitch = confirmsKeyReleases && released.subtracting(confirmedShoulderReleases)
            .contains { action(for: $0).switchBackwards != nil }
        reportedHeldKeys = keys
        if keys.isEmpty { awaitingKeyRelease = false }
        guard inputPermitted(verifyWindow: !newlyPressed.isEmpty, quiet: keys.isEmpty), !awaitingKeyRelease else { return }
        if cancelledSwitch { appSwitcher.finish(cancel: true) }
        else { appSwitcher.updateHeld(keys) }
        confirmedShoulderReleases.subtract(released)
        guard !keys.isEmpty else { stopHeldInput(); return }

        heldChords = heldChords.filter { keys.contains($0.key) }
        dispatchedChords.formIntersection(keys)
        if !keys.contains(.select) || !keys.contains(.a) { pendingReturn = nil }
        if !keys.contains(.select) || !keys.contains(.start) { pendingMissionControl = false }
        if confirmsKeyReleases && canBackspace {
            for chord in KPBChord.layout where newlyPressed.contains(chord.key) && keys.contains(chord.modifier) && chordEnabled(chord) {
                heldChords[chord.key] = chord
            }
        }

        lastHeldReport = ProcessInfo.processInfo.systemUptime
        if keys != previewHeldKeys { previewHeldKeys = keys }
        let previousSelectionDirections = selectionDirections
        let selectingKeys = updateSelectionInput(keys, newlyPressed: newlyPressed)
        if !keys.contains(.b) { pendingEscape = false }
        if !keys.contains(.a) { cancelAScroll() }
        if newlyPressed.contains(.a), heldChords[.a] == nil, !selectionButtons.contains(.a),
           (usesAScroll || usesSelectionDrag), !recording {
            aScrollPress = AScrollPress(startedAt: lastHeldReport, canScroll: AXIsProcessTrusted())
        }

        let scrollingKeys = usesAScroll && aScrollPress != nil
            ? keys.filter { $0 != voiceKey && $0.dpadDirection != nil && heldChords[$0] == nil } : []
        if !scrollingKeys.isEmpty, let press = aScrollPress {
            if !press.usedDirections && !press.canScroll { setStatus("请授权 Mac 辅助功能", kind: .inputPaused) }
            aScrollPress?.usedDirections = true
        }
        scrollDirections = aScrollPress?.canScroll == true ? Set(scrollingKeys.compactMap(\.dpadDirection)) : []
        let consumed = Set(scrollingKeys).union(selectingKeys).union(heldChords.keys)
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
        guard usesSelectionDrag, !recording, !appSwitcher.isActive, keys.isSuperset(of: modifiers),
              heldChords[.a] == nil, heldChords[.b] == nil,
              !keys.contains(where: { action(for: $0) == .modifier }),
              selectionChordActive || !newlyPressed.isDisjoint(with: modifiers) else {
            endSelectionDrag()
            return []
        }
        if !selectionChordActive {
            selectionChordActive = true
            selectionButtons.formUnion(modifiers)
            pendingEscape = false
            cancelAScroll()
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
            appSwitcher.finish(cancel: true)
            stopHeldInput()
            return
        }
        guard !appSwitcher.isActive else { return }
        guard inputPermitted() else { return }
        if !scrollDirections.isEmpty { MouseControl.scroll(scrollDirections) }
        stepPointer(at: now)
        if let backspace = backspaceRepeat, now >= backspace.next {
            if canBackspace, AXIsProcessTrusted(), backspace.focus.isCurrent(),
               keyTap(kVK_Delete, pid: backspace.focus.target.pid) {
                backspaceRepeat?.next = now + 0.10
                backspaceRepeat?.isRepeating = true
            } else {
                backspaceRepeat = nil
            }
        }
    }

    private func stepPointer(at now: TimeInterval) {
        guard !appSwitcher.isActive else { return }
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
        composerShortcuts.cancel()
        if !reportedHeldKeys.isEmpty { awaitingKeyRelease = true }
        appSwitcher.finish(cancel: true)
        stopHeldInput()
    }

    private func releaseAScroll() {
        guard let press = aScrollPress else { return }
        cancelAScroll()
        let now = ProcessInfo.processInfo.systemUptime
        // Only a confirmed short release without a direction runs A's tap binding.
        guard !press.usedDirections && now - press.startedAt < 0.25 else { return }
        performTap(for: .a)
    }

    private func cancelAScroll() {
        aScrollPress = nil
        scrollDirections.removeAll()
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
        cancelAScroll()
        endSelectionDrag()
        selectionButtons.removeAll()
        pendingEscape = false
        heldChords.removeAll()
        dispatchedChords.removeAll()
        confirmedShoulderReleases.removeAll()
        pendingReturn = nil
        pendingR1Press = nil
        pendingMissionControl = false
        if !previewHeldKeys.isEmpty { previewHeldKeys.removeAll() }
        refreshHeldFeedback()
    }

    private func clearHeldInput() {
        composerShortcuts.cancel()
        appSwitcher.finish(cancel: true)
        reportedHeldKeys.removeAll()
        awaitingKeyRelease = false
        inputBlockMessage = nil
        stopHeldInput()
    }

    private func startVoice() {
        composerShortcuts.cancel()
        screen.cancelAppFollow()
        guard !recording else {
            finishVoice("上一次录音仍在结束，请稍后再按", stopCapture: true)
            return
        }
        guard AXIsProcessTrusted() else { setStatus("请先授权 Mac 辅助功能", kind: .stopCapture); return }
        guard !settingUpBlackHole else { setStatus("等待 BlackHole 设置完成", kind: .stopCapture); return }
        guard let device = selectedDevice else { setStatus("请先在 Mac 选择虚拟麦克风", kind: .stopCapture); return }
        if voiceTool == .weType && !VoiceRouting.weTypeInstalled {
            setStatus("找不到微信输入法，请先安装", kind: .stopCapture)
            return
        }
        if let id = testID { finishTest(id, message: "") }
        do {
            if voiceTool == .weType { voiceRouting = try VoiceRouting(device: device) }
        } catch {
            setStatus(error.localizedDescription, kind: .stopCapture)
            return
        }
        let id = UUID()
        session = id
        recording = true
        voiceKeyWasReleased = false
        mouseHeldKeys.removeAll()
        cancelAScroll()
        endSelectionDrag()
        pendingEscape = false
        refreshHeldFeedback()
        pendingReturn = nil
        draining = false
        started = .now
        lastAudio = started
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, !self.draining else { return }
            if Date().timeIntervalSince(self.lastAudio) > 3 || Date().timeIntervalSince(self.started) > 93 {
                self.finishVoice("录音超时，已释放 Fn", stopCapture: true)
            }
        }
        if voiceRouting != nil {
            setStatus("正在准备微信输入法和录音设备")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                self?.startVoiceKey(for: id, device: device)
            }
        } else {
            startVoiceKey(for: id, device: device)
        }
    }

    private func startVoiceKey(for id: UUID, device: AudioDevice) {
        guard session == id, !draining, inputPermitted(verifyWindow: true) else { return }
        if voiceRouting?.isReady == false {
            guard Date().timeIntervalSince(started) < 0.8 else {
                finishVoice("微信输入法或录音设备未能切换", stopCapture: true)
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                self?.startVoiceKey(for: id, device: device)
            }
            return
        }
        // A default-input change can invalidate a running Core Audio graph.
        // Open the loopback only after the voice route is ready.
        do { try audio.open(device) }
        catch { finishVoice(error.localizedDescription, stopCapture: true); return }
        guard postKey(kVK_Function, down: true, flags: .maskSecondaryFn) else {
            finishVoice("无法触发语音键 Fn", stopCapture: true)
            return
        }
        heldVoiceKey = true
        // Keep the beginning of the speech while WeType is opening its recorder.
        guard audio.silence(milliseconds: 300),
              pendingVoiceAudio.isEmpty || audio.enqueuePCM(pendingVoiceAudio) else {
            finishVoice("无法将声音送入回环设备", stopCapture: true)
            return
        }
        pendingVoiceAudio.removeAll()
        setStatus("正在送音")
    }

    private func drainVoice() {
        guard let id = session, !draining else { return }
        guard heldVoiceKey else { finishVoice("按键已松开，请按住语音键说话"); return }
        draining = true
        let finish = { [weak self] in
            guard let self, self.session == id else { return }
            self.finishVoice("已结束，文字由输入法填入", waitForTranscription: true)
        }
        if !audio.silence(milliseconds: 100, completion: finish) { finish() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: finish)
    }

    private func finishVoice(_ status: String, stopCapture: Bool = false, waitForTranscription: Bool = false) {
        previewHeldKey = nil
        guard let id = session else { return }
        watchdog?.invalidate()
        watchdog = nil
        let shouldWait = waitForTranscription && heldVoiceKey && voiceRouting != nil
        if heldVoiceKey { _ = postKey(kVK_Function, down: false) }
        heldVoiceKey = false
        pendingVoiceAudio.removeAll()
        audio.close()

        if shouldWait {
            setStatus("已松开 Fn，等待微信输入法写入输入框")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, self.session == id else { return }
                self.completeVoice(status, stopCapture: stopCapture)
            }
        } else {
            completeVoice(status, stopCapture: stopCapture)
        }
    }

    private func completeVoice(_ status: String, stopCapture: Bool) {
        session = nil
        let restored = voiceRouting?.restore() ?? true
        voiceRouting = nil
        recording = false
        draining = false
        voiceKeyWasReleased = false
        let message = restored ? status : "\(status)。上次麦克风或输入法恢复失败，请检查 macOS 设置"
        setStatus(message, kind: stopCapture ? .stopCapture : .voiceFinished)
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
