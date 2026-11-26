import XCTest
@testable import KPBRemote

private final class FakeVoiceAudio: VoiceAudioDriving {
    var opened: AudioDevice?
    var pcm: [Data] = []
    var silenceCalls: [Int] = []
    var closeCount = 0
    var silenceResult = true
    var completesSilence = true

    func open(_ device: AudioDevice) throws { opened = device }
    func enqueuePCM(_ bytes: Data) -> Bool { pcm.append(bytes); return true }
    func silence(milliseconds: Int, completion: (() -> Void)?) -> Bool {
        silenceCalls.append(milliseconds)
        if completesSilence { completion?() }
        return silenceResult
    }
    func close() { closeCount += 1 }
}

private final class FakeVoiceRoute: VoiceRouteDriving {
    var isReady = true
    var changesSystemSettings = false
    var restoreResult = true
    private(set) var restoreCount = 0

    func restore() -> Bool {
        restoreCount += 1
        return restoreResult
    }
}

final class VoiceSessionControllerTests: XCTestCase {
    private let device = AudioDevice(id: "blackhole", name: "BlackHole 2ch", objectID: 1)

    func testManualVoiceLifecycleSendsAudioAndReleasesFunctionKey() {
        let audio = FakeVoiceAudio()
        var functionKeys: [Bool] = []
        var statuses: [(String, Wire.Status)] = []
        let controller = VoiceSessionController(
            audio: audio,
            postFunctionKey: { functionKeys.append($0); return true },
            schedule: { _, work in work() }
        )
        controller.onStatus = { statuses.append(($0, $1)) }

        XCTAssertTrue(controller.start(device: device, tool: .manual, accessibilityTrusted: true, settingUpBlackHole: false))
        controller.appendAudio(Data([1, 2, 3, 4]))
        controller.stop()

        XCTAssertFalse(controller.isRecording)
        XCTAssertEqual(functionKeys, [true, false])
        XCTAssertEqual(audio.silenceCalls, [300, 100])
        XCTAssertEqual(audio.pcm, [Data([1, 2, 3, 4])])
        XCTAssertEqual(audio.closeCount, 1)
        XCTAssertEqual(statuses.last?.1, .voiceFinished)
    }

    func testOpeningWeTypeBuffersSpeechAndWaitsForTranscriptionBeforeRestore() {
        let audio = FakeVoiceAudio()
        let route = FakeVoiceRoute()
        route.changesSystemSettings = true
        var scheduled: [(delay: TimeInterval, work: () -> Void)] = []
        let controller = VoiceSessionController(
            audio: audio,
            makeRoute: { _ in route },
            routeAvailable: { true },
            postFunctionKey: { _ in true },
            schedule: { delay, work in scheduled.append((delay, work)) }
        )

        XCTAssertTrue(controller.start(device: device, tool: .weType, accessibilityTrusted: true, settingUpBlackHole: false))
        XCTAssertTrue(controller.isRecording)
        XCTAssertFalse(controller.holdsFunctionKey)
        controller.appendAudio(Data([5, 6]))
        XCTAssertEqual(scheduled.map(\.delay), [0.18])

        scheduled.removeFirst().work()

        XCTAssertTrue(controller.holdsFunctionKey)
        XCTAssertEqual(audio.pcm, [Data([5, 6])])
        audio.completesSilence = false
        controller.stop()
        XCTAssertTrue(controller.isDraining)
        XCTAssertEqual(scheduled.map(\.delay), [3])
        XCTAssertEqual(route.restoreCount, 0)

        scheduled.removeFirst().work()
        XCTAssertEqual(scheduled.map(\.delay), [1])
        scheduled.removeFirst().work()

        XCTAssertFalse(controller.isRecording)
        XCTAssertEqual(route.restoreCount, 1)
    }

    func testAlreadyConfiguredWeTypeSkipsRoutingDelay() {
        let audio = FakeVoiceAudio()
        let route = FakeVoiceRoute()
        var scheduled: [(delay: TimeInterval, work: () -> Void)] = []
        var statuses: [String] = []
        let controller = VoiceSessionController(
            audio: audio,
            makeRoute: { _ in route },
            routeAvailable: { true },
            postFunctionKey: { _ in true },
            schedule: { delay, work in scheduled.append((delay, work)) }
        )
        controller.onStatus = { text, _ in statuses.append(text) }

        XCTAssertTrue(controller.start(device: device, tool: .weType, accessibilityTrusted: true, settingUpBlackHole: false))

        XCTAssertTrue(controller.holdsFunctionKey)
        XCTAssertEqual(audio.opened?.id, device.id)
        XCTAssertEqual(audio.silenceCalls, [300])
        XCTAssertTrue(scheduled.isEmpty)
        XCTAssertFalse(statuses.contains("正在准备微信输入法和录音设备"))
        controller.finish("测试结束")
    }

    func testReleaseDuringRoutingPreventsDelayedFnPress() {
        let audio = FakeVoiceAudio()
        let route = FakeVoiceRoute()
        route.changesSystemSettings = true
        var functionKeys: [Bool] = []
        var scheduled: [() -> Void] = []
        let controller = VoiceSessionController(
            audio: audio,
            makeRoute: { _ in route },
            routeAvailable: { true },
            postFunctionKey: { functionKeys.append($0); return true },
            schedule: { _, work in scheduled.append(work) }
        )
        XCTAssertTrue(controller.start(device: device, tool: .weType, accessibilityTrusted: true, settingUpBlackHole: false))

        controller.release()
        controller.appendAudio(Data([1, 2]))
        scheduled.removeFirst()()

        XCTAssertTrue(functionKeys.isEmpty)
        XCTAssertNil(audio.opened)
        controller.stop()
        XCTAssertFalse(controller.isRecording)
        XCTAssertEqual(route.restoreCount, 1)
    }

    func testFunctionKeyFailureClosesAudioAndEndsSession() {
        let audio = FakeVoiceAudio()
        var statuses: [(String, Wire.Status)] = []
        let controller = VoiceSessionController(audio: audio, postFunctionKey: { _ in false })
        controller.onStatus = { statuses.append(($0, $1)) }

        XCTAssertTrue(controller.start(device: device, tool: .manual, accessibilityTrusted: true, settingUpBlackHole: false))

        XCTAssertFalse(controller.isRecording)
        XCTAssertEqual(audio.closeCount, 1)
        XCTAssertEqual(statuses.last?.0, "无法触发语音键 Fn")
        XCTAssertEqual(statuses.last?.1, .stopCapture)
    }

    func testMissingWeTypeDoesNotStartAudio() {
        let audio = FakeVoiceAudio()
        let controller = VoiceSessionController(audio: audio, routeAvailable: { false })

        XCTAssertFalse(controller.start(device: device, tool: .weType, accessibilityTrusted: true, settingUpBlackHole: false))

        XCTAssertFalse(controller.isRecording)
        XCTAssertNil(audio.opened)
        XCTAssertTrue(audio.silenceCalls.isEmpty)
    }

    func testRestoreFailureIsReported() {
        let audio = FakeVoiceAudio()
        let route = FakeVoiceRoute()
        route.restoreResult = false
        var statuses: [(String, Wire.Status)] = []
        let controller = VoiceSessionController(
            audio: audio,
            makeRoute: { _ in route },
            routeAvailable: { true },
            postFunctionKey: { _ in true },
            schedule: { _, work in work() }
        )
        controller.onStatus = { statuses.append(($0, $1)) }
        controller.start(device: device, tool: .weType, accessibilityTrusted: true, settingUpBlackHole: false)

        controller.stop()

        XCTAssertTrue(statuses.last?.0.contains("恢复失败") == true)
        XCTAssertFalse(controller.isRecording)
    }

    func testTapWhileIdleSubmitsImmediately() {
        let controller = VoiceSessionController(audio: FakeVoiceAudio())
        var submissions = 0

        controller.submitAfterTranscription { submissions += 1 }

        XCTAssertEqual(submissions, 1)
    }

    func testTapAfterPhysicalReleaseWaitsForAudioTailAndRouteRestoration() {
        let audio = FakeVoiceAudio()
        let route = FakeVoiceRoute()
        var functionKeys: [Bool] = []
        var scheduled: [() -> Void] = []
        var submissions = 0
        let controller = VoiceSessionController(
            audio: audio, makeRoute: { _ in route },
            routeAvailable: { true },
            postFunctionKey: { functionKeys.append($0); return true },
            captureTranscriptionProbe: {
                XCTAssertEqual(functionKeys, [true])
                return { "语音草稿" }
            },
            schedule: { _, work in scheduled.append(work) }
        )
        controller.start(device: device, tool: .weType, accessibilityTrusted: true, settingUpBlackHole: false,
                         shortTapToSend: true)
        controller.submitAfterTranscription { XCTFail("The voice key is still held") }
        controller.release()
        controller.submitAfterTranscription {
            XCTAssertEqual(functionKeys, [true, false])
            XCTAssertEqual(route.restoreCount, 1)
            submissions += 1
        }
        controller.submitAfterTranscription { XCTFail("A submission is already queued") }
        controller.appendAudio(Data([1, 2]))
        audio.completesSilence = false
        controller.stop()

        XCTAssertEqual(audio.pcm, [Data([1, 2])])
        XCTAssertEqual(audio.silenceCalls, [300, 100])
        XCTAssertEqual(functionKeys, [true])
        XCTAssertEqual(submissions, 0)
        scheduled.removeFirst()()
        XCTAssertEqual(functionKeys, [true, false])
        XCTAssertEqual(submissions, 0)
        scheduled.removeFirst()()
        XCTAssertEqual(submissions, 0)
        scheduled.removeFirst()()
        XCTAssertEqual(submissions, 1)
    }

    func testManualVoiceCanQueueTapAfterFnRelease() {
        let audio = FakeVoiceAudio()
        var scheduled: [() -> Void] = []
        var submissions = 0
        var text: String?
        let controller = VoiceSessionController(
            audio: audio, postFunctionKey: { _ in true },
            captureTranscriptionProbe: { { text } },
            schedule: { _, work in scheduled.append(work) }
        )
        controller.start(device: device, tool: .manual, accessibilityTrusted: true, settingUpBlackHole: false,
                         shortTapToSend: true)
        controller.stop()
        XCTAssertFalse(controller.holdsFunctionKey)
        controller.submitAfterTranscription { submissions += 1 }
        XCTAssertEqual(submissions, 0)
        scheduled.removeFirst()()
        XCTAssertEqual(submissions, 0)
        text = "还在转写"
        scheduled.removeLast()()
        text = "转写完成"
        scheduled.removeLast()()
        XCTAssertEqual(submissions, 0)
        scheduled.removeLast()()
        XCTAssertEqual(submissions, 1)
        scheduled.removeFirst()()
        XCTAssertEqual(submissions, 1)
    }

    func testUnconfirmedTranscriptionRestoresRouteAndRequiresAnotherTap() {
        let route = FakeVoiceRoute()
        var statuses: [String] = []
        var submissions = 0
        let controller = VoiceSessionController(
            audio: FakeVoiceAudio(), makeRoute: { _ in route }, routeAvailable: { true },
            postFunctionKey: { _ in true }, captureTranscriptionProbe: { { nil } },
            schedule: { _, work in work() }
        )
        controller.onStatus = { text, _ in statuses.append(text) }
        controller.start(device: device, tool: .weType, accessibilityTrusted: true, settingUpBlackHole: false,
                         shortTapToSend: true)
        controller.release()
        controller.submitAfterTranscription { submissions += 1 }
        controller.stop()
        XCTAssertFalse(controller.isRecording)
        XCTAssertEqual(route.restoreCount, 1)
        XCTAssertEqual(submissions, 0)
        XCTAssertTrue(statuses.last?.contains("再短按发送") == true)

        controller.submitAfterTranscription { submissions += 1 }
        XCTAssertEqual(submissions, 1)
    }

    func testFailedFunctionKeyReleaseCancelsQueuedTapAndRestoresRoute() {
        let route = FakeVoiceRoute()
        var lastStatus: Wire.Status?
        let controller = VoiceSessionController(
            audio: FakeVoiceAudio(), makeRoute: { _ in route }, routeAvailable: { true },
            postFunctionKey: { down in down }, captureTranscriptionProbe: { { "草稿" } },
            schedule: { _, work in work() }
        )
        controller.onStatus = { _, kind in lastStatus = kind }
        controller.start(device: device, tool: .weType, accessibilityTrusted: true, settingUpBlackHole: false,
                         shortTapToSend: true)
        controller.release()
        controller.submitAfterTranscription { XCTFail("Fn release failed") }
        controller.stop()
        XCTAssertEqual(lastStatus, .stopCapture)
        XCTAssertEqual(route.restoreCount, 1)
        XCTAssertFalse(controller.isRecording)
    }

    func testStoppingOrDisablingCancelsQueuedSubmission() {
        let audio = FakeVoiceAudio()
        let route = FakeVoiceRoute()
        var scheduled: [() -> Void] = []
        let controller = VoiceSessionController(
            audio: audio, makeRoute: { _ in route }, routeAvailable: { true }, postFunctionKey: { _ in true },
            captureTranscriptionProbe: { { "草稿" } },
            schedule: { _, work in scheduled.append(work) }
        )
        for interrupt in [{ controller.cancelSubmission() }, { controller.finish("断线") }] {
            controller.start(device: device, tool: .weType, accessibilityTrusted: true, settingUpBlackHole: false,
                             shortTapToSend: true)
            controller.stop()
            controller.submitAfterTranscription { XCTFail("Cancelled input must never be submitted") }
            interrupt()
            scheduled.forEach { $0() }
            scheduled.removeAll()
        }
        XCTAssertFalse(controller.isRecording)
        XCTAssertEqual(route.restoreCount, 2)
    }
}
