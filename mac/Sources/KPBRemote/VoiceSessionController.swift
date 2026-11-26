import Carbon
import Foundation

protocol VoiceAudioDriving: AnyObject {
    func open(_ device: AudioDevice) throws
    func enqueuePCM(_ bytes: Data) -> Bool
    func silence(milliseconds: Int, completion: (() -> Void)?) -> Bool
    func close()
}

protocol VoiceRouteDriving: AnyObject {
    var isReady: Bool { get }
    var changesSystemSettings: Bool { get }
    func restore() -> Bool
}

extension AudioBridge: VoiceAudioDriving {}
extension VoiceRouting: VoiceRouteDriving {}

final class VoiceSessionController {
    var onRecordingChange: ((Bool) -> Void)?
    var onPreviewChange: ((Bool) -> Void)?
    var onStatus: ((String, Wire.Status) -> Void)?
    var onCancelTest: (() -> Void)?
    var permitsInput: ((Bool) -> Bool)?

    private let audio: VoiceAudioDriving
    private let makeRoute: (AudioDevice) throws -> VoiceRouteDriving
    private let routeAvailable: () -> Bool
    private let postFunctionKey: (Bool) -> Bool
    private let now: () -> Date
    private let schedule: (TimeInterval, @escaping () -> Void) -> Void
    private var routing: VoiceRouteDriving?
    private var session: UUID?
    private var watchdog: Timer?
    private var pendingAudio = Data()
    private var released = false
    private var pendingSubmission: (() -> Void)?
    private var waitForManualTranscription = false
    private var started = Date.distantPast
    private var lastAudio = Date.distantPast

    private(set) var isRecording = false
    private(set) var isDraining = false
    private(set) var holdsFunctionKey = false

    var canBackspace: Bool { !isRecording || (isDraining && !holdsFunctionKey) }

    init(
        audio: VoiceAudioDriving,
        makeRoute: @escaping (AudioDevice) throws -> VoiceRouteDriving = { try VoiceRouting(device: $0) },
        routeAvailable: @escaping () -> Bool = { VoiceRouting.weTypeInstalled },
        postFunctionKey: @escaping (Bool) -> Bool = { postKey(kVK_Function, down: $0, flags: .maskSecondaryFn) },
        now: @escaping () -> Date = { Date() },
        schedule: @escaping (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    ) {
        self.audio = audio
        self.makeRoute = makeRoute
        self.routeAvailable = routeAvailable
        self.postFunctionKey = postFunctionKey
        self.now = now
        self.schedule = schedule
    }

    @discardableResult
    func start(device: AudioDevice, tool: VoiceTool, accessibilityTrusted: Bool, settingUpBlackHole: Bool,
               waitForManualTranscription: Bool = false) -> Bool {
        guard !isRecording else {
            finish("上一次录音仍在结束，请稍后再按", stopCapture: true)
            return false
        }
        guard accessibilityTrusted else { status("请先授权 Mac 辅助功能", kind: .stopCapture); return false }
        guard !settingUpBlackHole else { status("等待 BlackHole 设置完成", kind: .stopCapture); return false }
        if tool == .weType && !routeAvailable() {
            status("找不到微信输入法，请先安装", kind: .stopCapture)
            return false
        }
        do {
            if tool == .weType { routing = try makeRoute(device) }
        } catch {
            status(error.localizedDescription, kind: .stopCapture)
            return false
        }
        onCancelTest?()
        let id = UUID()
        session = id
        released = false
        self.waitForManualTranscription = waitForManualTranscription
        isRecording = true
        onRecordingChange?(true)
        onPreviewChange?(true)
        isDraining = false
        started = now()
        lastAudio = started
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, !self.isDraining else { return }
            if self.now().timeIntervalSince(self.lastAudio) > 3 || self.now().timeIntervalSince(self.started) > 93 {
                self.finish("录音超时，已释放 Fn", stopCapture: true)
            }
        }
        if routing?.changesSystemSettings == true {
            status("正在准备微信输入法和录音设备")
            schedule(0.18) { [weak self] in self?.startFunctionKey(for: id, device: device) }
        } else {
            startFunctionKey(for: id, device: device)
        }
        return true
    }

    func appendAudio(_ bytes: Data) {
        lastAudio = now()
        if !holdsFunctionKey {
            if pendingAudio.count + bytes.count <= 32_000 { pendingAudio.append(bytes) }
        } else if !audio.enqueuePCM(bytes) {
            finish("音频输出中断，请检查回环设备", stopCapture: true)
        }
    }

    func release() {
        guard isRecording else { return }
        released = true
        onPreviewChange?(false)
    }

    func stop() {
        release()
        drain()
    }

    func submitAfterTranscription(_ submit: @escaping () -> Void) {
        if !isRecording {
            submit()
        } else if released && pendingSubmission == nil {
            pendingSubmission = submit
        }
    }

    func cancelSubmission() {
        pendingSubmission = nil
    }

    func finish(_ message: String, stopCapture: Bool = false, waitForTranscription: Bool = false) {
        onPreviewChange?(false)
        guard let id = session else { return }
        if !waitForTranscription || stopCapture { cancelSubmission() }
        watchdog?.invalidate()
        watchdog = nil
        let shouldWait = waitForTranscription && holdsFunctionKey && (routing != nil || waitForManualTranscription)
        if holdsFunctionKey { _ = postFunctionKey(false) }
        holdsFunctionKey = false
        pendingAudio.removeAll()
        audio.close()
        if shouldWait {
            status("已松开 Fn，等待语音转写写入输入框")
            schedule(1) { [weak self] in
                guard let self, self.session == id else { return }
                self.complete(message, stopCapture: stopCapture)
            }
        } else {
            complete(message, stopCapture: stopCapture)
        }
    }

    private func startFunctionKey(for id: UUID, device: AudioDevice) {
        // The release packet can arrive before the last PCM frame and the stop packet.
        guard session == id, !released, !isDraining, permitsInput?(true) != false else { return }
        if routing?.isReady == false {
            guard now().timeIntervalSince(started) < 0.8 else {
                finish("微信输入法或录音设备未能切换", stopCapture: true)
                return
            }
            schedule(0.04) { [weak self] in self?.startFunctionKey(for: id, device: device) }
            return
        }
        do { try audio.open(device) }
        catch { finish(error.localizedDescription, stopCapture: true); return }
        guard postFunctionKey(true) else {
            finish("无法触发语音键 Fn", stopCapture: true)
            return
        }
        holdsFunctionKey = true
        guard audio.silence(milliseconds: 300, completion: nil),
              pendingAudio.isEmpty || audio.enqueuePCM(pendingAudio) else {
            finish("无法将声音送入回环设备", stopCapture: true)
            return
        }
        pendingAudio.removeAll()
        status("正在送音")
    }

    private func drain() {
        guard let id = session, !isDraining else { return }
        guard holdsFunctionKey else { finish("按键已松开，请按住语音键说话"); return }
        isDraining = true
        let finish = { [weak self] in
            guard let self, self.session == id, self.holdsFunctionKey else { return }
            self.finish("已结束，文字由输入法填入", waitForTranscription: true)
        }
        if !audio.silence(milliseconds: 100, completion: finish) { finish() }
        schedule(3, finish)
    }

    private func complete(_ message: String, stopCapture: Bool) {
        session = nil
        let submit = pendingSubmission
        pendingSubmission = nil
        let restored = routing?.restore() ?? true
        routing = nil
        isRecording = false
        isDraining = false
        onRecordingChange?(false)
        let text = restored ? message : "\(message)。上次麦克风或输入法恢复失败，请检查 macOS 设置"
        status(text, kind: stopCapture ? .stopCapture : .voiceFinished)
        if restored { submit?() }
    }

    private func status(_ text: String, kind: Wire.Status = .info) {
        onStatus?(text, kind)
    }
}
