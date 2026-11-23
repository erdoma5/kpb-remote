import AVFoundation
import CoreAudio

struct AudioDevice: Identifiable, Equatable {
    let id: String
    let name: String
    let objectID: AudioDeviceID

    var isBlackHole2ch: Bool {
        id.caseInsensitiveCompare("BlackHole2ch_UID") == .orderedSame ||
            name.caseInsensitiveCompare("BlackHole 2ch") == .orderedSame
    }

    var isKnownLoopback: Bool {
        ["blackhole", "sayall", "miremotev", "loopback"].contains { name.lowercased().contains($0) }
    }

    static func loopbacks() -> [AudioDevice] {
        var property = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioDeviceID>.size else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        let result = ids.withUnsafeMutableBytes { bytes in
            AudioObjectGetPropertyData(system, &property, 0, nil, &size, bytes.baseAddress!)
        }
        guard result == noErr else { return [] }
        return ids.compactMap { id in
            guard hasStream(id, scope: kAudioObjectPropertyScopeInput),
                  hasStream(id, scope: kAudioObjectPropertyScopeOutput),
                  let uid = stringProperty(id, selector: kAudioDevicePropertyDeviceUID),
                  let name = stringProperty(id, selector: kAudioObjectPropertyName) else { return nil }
            let device = AudioDevice(id: uid, name: name, objectID: id)
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyTransportType,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var transport: UInt32 = 0
            var bytes = UInt32(MemoryLayout<UInt32>.size)
            _ = AudioObjectGetPropertyData(id, &address, 0, nil, &bytes, &transport)
            return device.isKnownLoopback || transport == kAudioDeviceTransportTypeVirtual ? device : nil
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func hasStream(_ id: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams, mScope: scope, mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func stringProperty(_ id: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}

final class AudioBridge {
    private static let rate = 16_000.0
    private let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var playbackID = UUID()
    private var queuedFrames = 0

    func open(_ device: AudioDevice) throws {
        close()
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        guard let output = engine.outputNode.audioUnit else { throw AudioError.noOutput }
        var id = device.objectID
        let status = AudioUnitSetProperty(
            output, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
            &id, UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        guard status == noErr else { throw AudioError.device(status) }
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.start()
        player.play()
        self.engine = engine
        self.player = player
    }

    func enqueuePCM(_ bytes: Data) -> Bool {
        let frames = bytes.count / 2
        guard bytes.count.isMultiple(of: 2), frames > 0,
              let buffer = buffer(frames: frames), let channel = buffer.floatChannelData?[0] else { return false }
        bytes.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: UInt8.self)
            for index in 0..<frames {
                let low = UInt16(samples[index * 2])
                let high = UInt16(samples[index * 2 + 1]) << 8
                channel[index] = Float(Int16(bitPattern: low | high)) / 32_768
            }
        }
        return schedule(buffer)
    }

    @discardableResult
    func silence(milliseconds: Int, completion: (() -> Void)? = nil) -> Bool {
        let frames = milliseconds * Int(Self.rate) / 1_000
        guard let buffer = buffer(frames: frames), let samples = buffer.floatChannelData?[0] else { return false }
        samples.update(repeating: 0, count: frames)
        return schedule(buffer, completion: completion)
    }

    func testTone(completion: @escaping () -> Void) -> Bool {
        let frames = Int(Self.rate / 2)
        guard let buffer = buffer(frames: frames), let samples = buffer.floatChannelData?[0] else { return false }
        for index in 0..<frames {
            let envelope = min(1.0, Double(min(index, frames - index)) / 320)
            samples[index] = Float(sin(2 * .pi * 440 * Double(index) / Self.rate) * 0.2 * envelope)
        }
        return schedule(buffer, completion: completion)
    }

    func close() {
        playbackID = UUID()
        queuedFrames = 0
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
    }

    private func buffer(frames: Int) -> AVAudioPCMBuffer? {
        let count = AVAudioFrameCount(frames)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)
        buffer?.frameLength = count
        return buffer
    }

    private func schedule(_ buffer: AVAudioPCMBuffer, completion: (() -> Void)? = nil) -> Bool {
        let frames = Int(buffer.frameLength)
        guard let player, engine?.isRunning == true, queuedFrames + frames <= Int(Self.rate * 2) else { return false }
        let id = playbackID
        queuedFrames += frames
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.playbackID == id else { return }
                self.queuedFrames -= frames
                completion?()
            }
        }
        return true
    }

    private enum AudioError: LocalizedError {
        case noOutput
        case device(OSStatus)

        var errorDescription: String? {
            switch self {
            case .noOutput: return "Core Audio 输出不可用"
            case .device(let status): return "无法打开所选回环设备（\(status)）"
            }
        }
    }
}
