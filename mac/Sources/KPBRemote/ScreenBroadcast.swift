import AppKit
import ApplicationServices
import Combine
import ScreenCaptureKit
import LiveKitWebRTC

enum ScreenSource: Hashable {
    case mainDisplay
    case display(CGDirectDisplayID)
    case window(CGWindowID)

    var isWindow: Bool {
        if case .window = self { return true }
        return false
    }
}

struct ScreenChoice: Identifiable {
    let id: ScreenSource
    let name: String
}

// Signaling and session state are owned by the main queue, as is RemoteServer.
final class ScreenBroadcast: ObservableObject {
    private static let sharingPreference = "allowPairedDesktop"
    @Published private(set) var allowed = false
    @Published private(set) var choices = [ScreenChoice(id: .mainDisplay, name: "主显示器（整屏）")]
    @Published private(set) var status = "远程桌面未开启"
    @Published private(set) var active = false
    @Published var followsAppDisplay = UserDefaults.standard.object(forKey: "followsAppDisplay") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(followsAppDisplay, forKey: "followsAppDisplay")
            if !followsAppDisplay { cancelAppFollow() }
        }
    }
    @Published var selected: ScreenSource = .mainDisplay {
        didSet {
            if selected != oldValue {
                cancelAppFollow()
                changeFilter()
            }
        }
    }

    var send: ((UInt8, Data) -> Void)?
    var onControlInvalidated: (() -> Void)?
    var displayShortcutMask: UInt8 = 0 {
        didSet { if displayShortcutMask != oldValue { publishSourceInfo() } }
    }
    private var session: ScreenVideoSession?
    private var negotiation: UUID?
    private var installedSource: ScreenSource?
    private var windowCheck: (id: CGWindowID, time: TimeInterval, match: DesktopInput.Target?)?
    private var filterChange: Task<Void, Error>?
    private var appFollow: Task<Void, Never>?
    private var pointerLanding: (pid: pid_t?, point: CGPoint)?
    private var viewportTimer: DispatchSourceTimer?
    private var displayObserver: AnyCancellable?
    private var lastSourceInfo: Data?
    private var lastViewportGeometry: Data?
    private var lastViewportPointer: Data?
    private var pointerInputPending = false
    private var touchToken: UInt32 = 0
    private var touchGeometry: ViewportGeometry?

    init() {
        if UserDefaults.standard.bool(forKey: Self.sharingPreference) {
            allowed = CGPreflightScreenCaptureAccess()
            status = allowed ? "等待 KPB 进入桌面" : "请允许 KPB Remote 录制屏幕，授权后重新打开 App"
        }
    }

    func setAllowed(_ value: Bool) {
        guard value else {
            UserDefaults.standard.set(false, forKey: Self.sharingPreference)
            allowed = false
            stop("Mac 已关闭远程桌面", notify: true)
            return
        }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            status = "请允许 KPB Remote 录制屏幕，授权后重新打开 App"
            return
        }
        allowed = true
        UserDefaults.standard.set(true, forKey: Self.sharingPreference)
        status = "等待 KPB 进入桌面"
        refreshSources()
    }

    func refreshSources() {
        guard allowed else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let content = try await Self.shareableContent()
                guard self.allowed else { return }
                let otherDisplays = content.displays.filter { $0.displayID != CGMainDisplayID() }
                    .sorted { ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY) }
                let names = otherDisplays.map { display in
                    let name = NSScreen.screens.first {
                        ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32) == display.displayID
                    }?.localizedName ?? "显示器"
                    return name
                }
                let displays = otherDisplays.enumerated().map { index, display in
                    let name = names[index]
                    let label = names.filter { $0 == name }.count > 1 ? "\(name) \(index + 1)" : name
                    return ScreenChoice(id: .display(display.displayID), name: "\(label)（整屏）")
                }
                let windows = content.windows.compactMap { window -> ScreenChoice? in
                    guard let app = window.owningApplication,
                          window.windowLayer == 0, window.frame.width >= 80, window.frame.height >= 60,
                          let title = window.title, !title.isEmpty else { return nil }
                    return ScreenChoice(id: .window(window.windowID), name: "\(app.applicationName) · \(title)")
                }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                let main = ScreenChoice(id: .mainDisplay, name: "主显示器（整屏）")
                self.choices = [main] + displays + windows
            } catch {
                self.status = "无法读取共享来源，请检查屏幕录制权限"
            }
        }
    }

    func acceptOffer(_ offer: String, usesViewport: Bool = false, detailed: Bool = false) {
        guard allowed else {
            report(status == "远程桌面未开启" || status == "Mac 已关闭远程桌面"
                   ? "请先在 Mac 的「远程桌面」开启共享" : status, terminal: true)
            return
        }
        let media = offer.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("m=") }
        guard media.count == 1, media[0].hasPrefix("m=video "), offer.contains("a=recvonly") else {
            report("串流请求必须是单路只读视频", terminal: true)
            return
        }
        stop("正在建立视频连接")
        let id = UUID()
        negotiation = id
        report(status)
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let source = self.selected
                let filter = try await Self.filter(for: source)
                guard self.negotiation == id else { return }
                let stream = ScreenVideoSession(usesViewport: usesViewport, detailed: detailed)
                self.session = stream
                self.installedSource = source
                stream.onAnswer = { [weak self] answer in
                    guard let self, self.negotiation == id else { return }
                    self.send?(Wire.screenAnswer, Data(answer.utf8))
                }
                stream.onState = { [weak self] connected in
                    guard let self, self.negotiation == id else { return }
                    if connected {
                        self.active = true
                        self.status = "正在向 KPB 共享画面"
                        self.report(self.status)
                        self.startViewportUpdates()
                    } else {
                        self.stop("视频连接已中断", notify: true)
                    }
                }
                stream.onCaptureFailure = { [weak self] in
                    guard let self, self.negotiation == id else { return }
                    self.stop("无法继续采集所选画面，请重新选择来源", notify: true)
                }
                try await stream.start(filter: filter, offer: offer)
                if self.negotiation == id, source != self.selected { self.changeFilter() }
            } catch {
                guard self.negotiation == id else { return }
                self.stop(error.localizedDescription, notify: true)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self, self.negotiation == id, !self.active else { return }
            self.stop("视频连接超时，请确认两端在同一局域网", notify: true)
        }
    }

    func stop(_ reason: String = "串流已结束", notify: Bool = false) {
        let wasStreaming = negotiation != nil
        negotiation = nil
        installedSource = nil
        cancelAppFollow()
        pointerLanding = nil
        windowCheck = nil
        filterChange?.cancel()
        filterChange = nil
        viewportTimer?.cancel()
        viewportTimer = nil
        displayObserver = nil
        lastSourceInfo = nil
        lastViewportGeometry = nil
        lastViewportPointer = nil
        pointerInputPending = false
        touchGeometry = nil
        let old = session
        session = nil
        old?.close()
        active = false
        status = reason
        if wasStreaming { onControlInvalidated?() }
        if notify { report(reason, terminal: true) }
    }

    var pointerBounds: CGRect? {
        guard active, let installedSource else { return nil }
        let id: CGDirectDisplayID
        switch installedSource {
        case .mainDisplay: id = CGMainDisplayID()
        case .display(let display): id = display
        case .window: return nil
        }
        let bounds = CGDisplayBounds(id)
        return bounds.width > 1 && bounds.height > 1 ? bounds : nil
    }

    var selectionBounds: CGRect? {
        pointerBounds ?? session?.viewportGeometry?.screenBounds
    }

    func cancelAppFollow() {
        appFollow?.cancel()
        appFollow = nil
    }

    private static func desktopDisplays() -> [(id: CGDirectDisplayID, name: String, bounds: CGRect)] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let id = number.uint32Value
            return (id, screen.localizedName, CGDisplayBounds(id))
        }.sorted {
            let main = CGMainDisplayID()
            if $0.id == main || $1.id == main { return $0.id == main && $1.id != main }
            return ($0.bounds.minX, $0.bounds.minY, $0.id) < ($1.bounds.minX, $1.bounds.minY, $1.id)
        }
    }

    func stepDisplay(by step: Int) -> String? {
        guard active, installedSource == selected else { return "桌面尚未准备好" }
        guard !selected.isWindow else { return "整屏共享时可切屏" }
        let displays = Self.desktopDisplays()
        guard displays.count > 1 else { return "只有一块显示器" }
        let currentID: CGDirectDisplayID
        if case .display(let id) = selected { currentID = id } else { currentID = CGMainDisplayID() }
        let current = displays.firstIndex { $0.id == currentID } ?? 0
        let next = displays[(current + displays.count + step) % displays.count]
        pointerLanding = (nil, CGPoint(x: next.bounds.midX, y: next.bounds.midY))
        selected = next.id == CGMainDisplayID() ? .mainDisplay : .display(next.id)
        return nil
    }

    func followAppSwitch(from previousPID: pid_t) {
        cancelAppFollow()
        guard followsAppDisplay, active, installedSource == selected, !selected.isWindow else { return }
        let displays = Self.desktopDisplays()
        guard displays.count > 1 else { return }
        let current: CGDirectDisplayID
        if case .display(let id) = selected { current = id } else { current = CGMainDisplayID() }
        appFollow = Task { @MainActor [weak self] in
            var previous: (pid: pid_t, bounds: CGRect)?
            for _ in 0..<10 {
                do { try await Task.sleep(for: .milliseconds(85)) } catch { return }
                guard let self, self.active, self.followsAppDisplay, !self.selected.isWindow else { return }
                let front = DesktopInput.frontWindow(after: previousPID)
                defer { previous = front }
                guard let front, previous?.pid == front.pid, previous?.bounds == front.bounds else { continue }
                var bestID = current
                var bestArea: CGFloat = 0
                var landing: CGRect = .null
                for display in displays {
                    let id = display.id
                    let overlap = display.bounds.intersection(front.bounds)
                    guard !overlap.isEmpty else { continue }
                    let area = overlap.width * overlap.height
                    if area > bestArea || (area == bestArea && id == current) {
                        bestID = id
                        bestArea = area
                        landing = overlap
                    }
                }
                guard bestID != current else { return }
                self.pointerLanding = (front.pid, CGPoint(x: landing.midX, y: landing.midY))
                self.selected = bestID == CGMainDisplayID() ? .mainDisplay : .display(bestID)
                return
            }
        }
    }

    private func changeFilter() {
        let landing = pointerLanding
        pointerLanding = nil
        guard let session, session.capturing else { return }
        let source = selected
        installedSource = nil
        invalidateTouchTarget()
        windowCheck = nil
        onControlInvalidated?()
        filterChange?.cancel()
        session.enabledFrames(false)
        if session.usesViewport {
            send?(Wire.screenViewport, Data([ViewportPacket.switching]))
            publishPointer(Data([ViewportPacket.hidden]))
        }
        let previous = filterChange
        let id = negotiation
        filterChange = Task { @MainActor [weak self, weak session] in
            _ = await previous?.result
            try Task.checkCancellation()
            guard let self, let session, self.session === session else { return }
            do {
                let filter = try await Self.filter(for: source)
                try Task.checkCancellation()
                guard self.session === session else { return }
                try await session.change(filter: filter)
                try Task.checkCancellation()
                guard self.negotiation == id else { return }
                if session.usesViewport { self.resetViewport() }
                session.enabledFrames(true)
                self.installedSource = source
                if let landing, landing.pid == nil || NSWorkspace.shared.frontmostApplication?.processIdentifier == landing.pid,
                   let bounds = self.pointerBounds, bounds.contains(landing.point), AXIsProcessTrusted() {
                    _ = MouseControl.move(to: landing.point)
                }
                self.publishSourceInfo()
                self.status = "已切换共享画面"
                self.report(self.status)
            } catch is CancellationError {
                return
            } catch {
                guard self.negotiation == id, !Task.isCancelled else { return }
                self.stop("所选画面不可用，请重新选择来源", notify: true)
            }
        }
    }

    func inputBlockReason(verifyWindow: Bool) -> String? {
        guard negotiation != nil else { return nil }
        guard active, let installedSource, installedSource == selected else { return "画面准备中，远程输入已暂停" }
        guard case .window(let id) = installedSource else { return nil }
        let message = "前台与共享窗口不同，远程输入已暂停。请在 Mac 切回此窗口或选择整屏。"
        let now = ProcessInfo.processInfo.systemUptime
        // Recheck the focused window on held input, and refresh the Window Server list for discrete actions.
        if !verifyWindow, let check = windowCheck, check.id == id, now - check.time < 0.20 {
            if let target = check.match {
                if target.isCurrent() { return nil }
            } else {
                return message
            }
        }
        let match = DesktopInput.frontmostTarget(timeout: 0.05).flatMap { target in
            DesktopInput.matchesSharedWindow(id, target: target) ? target : nil
        }
        windowCheck = (id, now, match)
        return match == nil ? message : nil
    }

    func notePointerInput() {
        if viewportTimer != nil { pointerInputPending = true }
    }

    func touchPosition(token: UInt32, x: UInt16, y: UInt16) -> CGPoint? {
        guard active, installedSource == selected, token == touchToken, let touchGeometry,
              let geometry = session?.viewportGeometry, geometry.hasSameTouchLayout(as: touchGeometry) else { return nil }
        return geometry.touchPosition(x: x, y: y)
    }

    private func startViewportUpdates() {
        guard session?.usesViewport == true, viewportTimer == nil else { return }
        resetViewport()
        publishSourceInfo()
        displayObserver = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.publishSourceInfo() }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: MouseControl.stepInterval, leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in self?.publishViewport() }
        viewportTimer = timer
        timer.resume()
    }

    private func resetViewport() {
        lastSourceInfo = nil
        lastViewportGeometry = nil
        lastViewportPointer = nil
        pointerInputPending = false
        touchGeometry = nil
        send?(Wire.screenViewport, Data([ViewportPacket.reset]))
    }

    private func publishSourceInfo() {
        guard active, session?.usesViewport == true, installedSource == selected else { return }
        let packet: Data
        if selected.isWindow {
            packet = Data([ViewportPacket.sourceInfo, 0, 0, 0]) + Data("指定窗口".utf8)
        } else {
            let displays = Self.desktopDisplays()
            let id: CGDirectDisplayID
            if case .display(let display) = selected { id = display } else { id = CGMainDisplayID() }
            guard let index = displays.firstIndex(where: { $0.id == id }) else { return }
            packet = Data([ViewportPacket.sourceInfo, UInt8(clamping: index + 1),
                           UInt8(clamping: displays.count), displayShortcutMask]) + Data(displays[index].name.utf8)
        }
        guard packet != lastSourceInfo else { return }
        lastSourceInfo = packet
        send?(Wire.screenViewport, packet)
    }

    private func publishViewport() {
        let pointerWasDriven = pointerInputPending
        pointerInputPending = false
        guard let geometry = session?.viewportGeometry else {
            invalidateTouchTarget()
            publishPointer(Data([ViewportPacket.hidden]))
            return
        }
        let content = geometry.contentPacket
        if lastViewportGeometry != content {
            send?(Wire.screenViewport, content)
            lastViewportGeometry = content
        }
        if installedSource == selected, touchGeometry.map({ geometry.hasSameTouchLayout(as: $0) }) != true {
            touchToken = touchToken == UInt32.max ? 1 : touchToken + 1
            touchGeometry = geometry
            send?(Wire.screenViewport, ViewportPacket.touchTargetPacket(touchToken))
            session?.refreshTouchVideo(for: geometry)
        }
        guard let pointer = CGEvent(source: nil)?.location, let packet = geometry.pointerPacket(at: pointer) else {
            publishPointer(Data([ViewportPacket.hidden]))
            return
        }
        publishPointer(packet, force: pointerWasDriven)
    }

    private func invalidateTouchTarget() {
        guard touchGeometry != nil else { return }
        touchGeometry = nil
        send?(Wire.screenViewport, ViewportPacket.touchTargetPacket(0))
    }

    private func publishPointer(_ packet: Data, force: Bool = false) {
        guard force || lastViewportPointer != packet else { return }
        lastViewportPointer = packet
        send?(Wire.screenViewport, packet)
    }

    private func report(_ message: String, terminal: Bool = false) {
        send?(Wire.screenStatus, Data([terminal ? 1 : 0]) + Data(message.utf8))
    }

    private static func shareableContent() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    private static func filter(for source: ScreenSource) async throws -> SCContentFilter {
        let content = try await shareableContent()
        switch source {
        case .mainDisplay, .display:
            let id: CGDirectDisplayID
            if case .display(let chosen) = source { id = chosen } else { id = CGMainDisplayID() }
            guard let display = content.displays.first(where: { $0.displayID == id }) else {
                throw ScreenError("所选显示器不可用，请解锁 Mac 或重新选择")
            }
            return SCContentFilter(display: display, excludingWindows: [])
        case .window(let id):
            guard let window = content.windows.first(where: { $0.windowID == id }) else {
                throw ScreenError("所选窗口已关闭或不可见，请重新选择")
            }
            return SCContentFilter(desktopIndependentWindow: window)
        }
    }
}

private struct ScreenError: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

private struct DesktopVideoFormat {
    static let framesPerSecond: Int32 = 20
    let width: Int32
    let height: Int32
    let startBitrate: Int
    let maximumBitrate: Int
    let keepsResolution: Bool

    static let standard = Self(width: 960, height: 720, startBitrate: 2_400_000,
                               maximumBitrate: 4_800_000, keepsResolution: false)
    static let detailed = Self(width: 1440, height: 1080, startBitrate: 4_000_000,
                               maximumBitrate: 8_000_000, keepsResolution: true)
}

private final class ScreenVideoSession: NSObject, LKRTCPeerConnectionDelegate, SCStreamDelegate {
    private static let sslInitialized = LKRTCInitializeSSL()
    var onAnswer: ((String) -> Void)?
    var onState: ((Bool) -> Void)?
    var onCaptureFailure: (() -> Void)?

    private let factory: LKRTCPeerConnectionFactory
    private let output: ScreenFrames
    private let track: LKRTCVideoTrack
    let usesViewport: Bool
    private let format: DesktopVideoFormat
    var viewportGeometry: ViewportGeometry? { output.latestViewport() }
    private var peer: LKRTCPeerConnection?
    private var stream: SCStream?
    private var closed = false
    private var answerSent = false
    private var localDescriptionSet = false
    private(set) var capturing = false

    init(usesViewport: Bool, detailed: Bool) {
        _ = Self.sslInitialized
        self.usesViewport = usesViewport
        let profile: DesktopVideoFormat = detailed ? .detailed : .standard
        format = profile
        let encoder = LKRTCDefaultVideoEncoderFactory()
        if let h264 = LKRTCDefaultVideoEncoderFactory.supportedCodecs().first(where: { $0.name == "H264" }) {
            encoder.preferredCodec = h264
        }
        factory = LKRTCPeerConnectionFactory(encoderFactory: encoder, decoderFactory: LKRTCDefaultVideoDecoderFactory())
        let video = factory.videoSource(forScreenCast: true)
        track = factory.videoTrack(with: video, trackId: "kpb-screen")
        output = ScreenFrames(source: video, usesViewport: usesViewport, format: profile)
        super.init()
    }

    @MainActor
    func start(filter: SCContentFilter, offer: String) async throws {
        let config = LKRTCConfiguration()
        config.iceServers = []
        config.sdpSemantics = .unifiedPlan
        let options = LKRTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let connection = factory.peerConnection(with: config, constraints: options, delegate: self) else {
            throw ScreenError("无法开启 WebRTC 视频连接")
        }
        peer = connection
        try await connection.setRemoteDescription(LKRTCSessionDescription(type: .offer, sdp: offer))
        try ensureOpen()
        guard let sender = connection.add(track, streamIds: ["screen"]) else { throw ScreenError("无法添加屏幕视频轨道") }
        _ = connection.setBweMinBitrateBps(nil, currentBitrateBps: NSNumber(value: format.startBitrate),
                                          maxBitrateBps: NSNumber(value: format.maximumBitrate))
        let sdp: LKRTCSessionDescription = try await withCheckedThrowingContinuation { continuation in
            connection.answer(for: options) { answer, error in
                if let answer { continuation.resume(returning: answer) }
                else { continuation.resume(throwing: error ?? ScreenError("无法协商视频格式")) }
            }
        }
        try ensureOpen()
        let captureConfig = SCStreamConfiguration()
        captureConfig.width = Int(format.width)
        captureConfig.height = Int(format.height)
        captureConfig.scalesToFit = true
        captureConfig.preservesAspectRatio = true
        captureConfig.minimumFrameInterval = CMTime(value: 1, timescale: DesktopVideoFormat.framesPerSecond)
        captureConfig.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        captureConfig.queueDepth = 3
        captureConfig.capturesAudio = false
        captureConfig.showsCursor = !usesViewport
        output.setViewportFallback(filter.contentRect)
        let capture = SCStream(filter: filter, configuration: captureConfig, delegate: self)
        stream = capture
        try capture.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
        try await capture.startCapture()
        if closed {
            try? await capture.stopCapture()
            return
        }
        capturing = true
        try await connection.setLocalDescription(sdp)
        try ensureOpen()
        if format.keepsResolution {
            let parameters = sender.parameters
            parameters.degradationPreference = NSNumber(value: LKRTCDegradationPreference.maintainResolution.rawValue)
            sender.parameters = parameters
        }
        localDescriptionSet = true
        sendAnswerIfReady(connection)
    }

    @MainActor
    func change(filter: SCContentFilter) async throws {
        try await stream?.updateContentFilter(filter)
        output.setViewportFallback(filter.contentRect)
    }

    func enabledFrames(_ enabled: Bool) { output.setEnabled(enabled) }

    func refreshTouchVideo(for geometry: ViewportGeometry) { output.refreshTouchVideo(for: geometry) }

    func close() {
        closed = true
        capturing = false
        output.setEnabled(false)
        peer?.close()
        peer = nil
        if let capture = stream { Task { try? await capture.stopCapture() } }
        stream = nil
    }

    private func ensureOpen() throws {
        if closed { throw CancellationError() }
    }

    private func sendAnswerIfReady(_ peer: LKRTCPeerConnection) {
        guard self.peer === peer, localDescriptionSet, !answerSent, peer.iceGatheringState == .complete,
              let answer = peer.localDescription else { return }
        answerSent = true
        onAnswer?(answer.sdp)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closed else { return }
            self.onCaptureFailure?()
        }
    }

    func peerConnection(_ peer: LKRTCPeerConnection, didChange newState: LKRTCIceGatheringState) {
        if newState == .complete {
            DispatchQueue.main.async { [weak self] in self?.sendAnswerIfReady(peer) }
        }
    }

    func peerConnection(_ peer: LKRTCPeerConnection, didChange newState: LKRTCPeerConnectionState) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.peer === peer else { return }
            if newState == .connected { self.onState?(true) }
            if newState == .failed || newState == .closed { self.onState?(false) }
        }
    }

    func peerConnection(_ peer: LKRTCPeerConnection, didChange stateChanged: LKRTCSignalingState) {}
    func peerConnection(_ peer: LKRTCPeerConnection, didAdd stream: LKRTCMediaStream) {}
    func peerConnection(_ peer: LKRTCPeerConnection, didRemove stream: LKRTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peer: LKRTCPeerConnection) {}
    func peerConnection(_ peer: LKRTCPeerConnection, didChange newState: LKRTCIceConnectionState) {}
    func peerConnection(_ peer: LKRTCPeerConnection, didGenerate candidate: LKRTCIceCandidate) {}
    func peerConnection(_ peer: LKRTCPeerConnection, didRemove candidates: [LKRTCIceCandidate]) {}
    func peerConnection(_ peer: LKRTCPeerConnection, didOpen dataChannel: LKRTCDataChannel) {}
}

private final class ScreenFrames: NSObject, SCStreamOutput {
    let queue = DispatchQueue(label: "app.kpb.remote.screen", qos: .userInteractive)
    private let source: LKRTCVideoSource
    private let capturer: LKRTCVideoCapturer
    private let lock = NSLock()
    private let viewportLock = NSLock()
    private let usesViewport: Bool
    private var enabled = true
    private var viewport: ViewportGeometry?
    private var viewportFallback: CGRect = .zero
    private var lastCapture: (frame: LKRTCVideoFrame, arrival: UInt64)?

    init(source: LKRTCVideoSource, usesViewport: Bool, format: DesktopVideoFormat) {
        self.source = source
        self.usesViewport = usesViewport
        capturer = LKRTCVideoCapturer(delegate: source)
        super.init()
        source.adaptOutputFormat(toWidth: format.width, height: format.height, fps: DesktopVideoFormat.framesPerSecond)
    }

    func setEnabled(_ value: Bool) {
        lock.lock()
        enabled = value
        if !value {
            viewportLock.withLock { viewport = nil }
            lastCapture = nil
        }
        lock.unlock()
    }

    func setViewportFallback(_ bounds: CGRect) {
        lock.lock()
        viewportFallback = bounds
        lock.unlock()
    }

    func latestViewport() -> ViewportGeometry? {
        viewportLock.withLock { viewport }
    }

    func refreshTouchVideo(for geometry: ViewportGeometry) {
        // A static screen may stop producing frames before the receiver gets the new touch target.
        for delay in [75, 175, 350] {
            queue.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self] in
                guard let self else { return }
                self.lock.withLock {
                    guard self.enabled, let capture = self.lastCapture,
                          self.latestViewport()?.hasSameTouchLayout(as: geometry) == true else { return }
                    let elapsed = DispatchTime.now().uptimeNanoseconds - capture.arrival
                    guard elapsed >= 60_000_000 else { return }
                    let frame = LKRTCVideoFrame(buffer: capture.frame.buffer, rotation: capture.frame.rotation,
                                               timeStampNs: capture.frame.timeStampNs + Int64(elapsed))
                    self.source.capturer(self.capturer, didCapture: frame)
                }
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let info = attachments.first, info[.status] as? Int == SCFrameStatus.complete.rawValue,
              let image = CMSampleBufferGetImageBuffer(sample) else { return }
        lock.lock()
        defer { lock.unlock() }
        guard enabled else { return }
        let timestamp = sample.presentationTimeStamp.convertScale(1_000_000_000, method: .default).value
        let buffer = LKRTCCVPixelBuffer(pixelBuffer: image)
        let frame = LKRTCVideoFrame(buffer: buffer, rotation: ._0, timeStampNs: timestamp)
        if usesViewport {
            let next = ViewportGeometry(info: info, videoWidth: CVPixelBufferGetWidth(image),
                                        videoHeight: CVPixelBufferGetHeight(image), fallback: viewportFallback)
            lastCapture = (frame, DispatchTime.now().uptimeNanoseconds)
            viewportLock.withLock { viewport = next }
        }
        source.capturer(capturer, didCapture: frame)
    }
}
