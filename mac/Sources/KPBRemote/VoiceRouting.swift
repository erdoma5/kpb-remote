import Carbon
import CoreAudio
import Foundation

enum VoiceTool: String, CaseIterable, Identifiable {
    case weType
    case manual

    var id: String { rawValue }
    var title: String { self == .weType ? "微信输入法" : "沿用当前设置" }
}

struct VoiceRoutePlan {
    let changesInput: Bool
    let changesSource: Bool
    var changesSystemSettings: Bool { changesInput || changesSource }

    init(currentInput: AudioDeviceID, targetInput: AudioDeviceID, currentSource: String, targetSource: String) {
        changesInput = currentInput != targetInput
        changesSource = currentSource != targetSource
    }
}

/// Borrows the system input and keyboard input source for one voice session.
/// Only restores selections that still belong to this session.
final class VoiceRouting {
    private static let weTypeID = "com.tencent.inputmethod.wetype.pinyin"
    private let targetInput: AudioDeviceID
    private var previousInput: AudioDeviceID?
    private var previousSource: String?

    init(device: AudioDevice) throws {
        targetInput = device.objectID
        guard let input = Self.defaultInput() else { throw RoutingError.readInput }
        guard let source = Self.currentSourceID() else { throw RoutingError.readSource }
        let plan = VoiceRoutePlan(currentInput: input, targetInput: targetInput,
                                  currentSource: source, targetSource: Self.weTypeID)

        do {
            if plan.changesInput {
                try Self.selectInput(targetInput)
                previousInput = input
            }
            if plan.changesSource {
                guard let weType = Self.source(withID: Self.weTypeID, includeDisabled: true) else {
                    throw RoutingError.weTypeMissing
                }
                if Self.source(withID: Self.weTypeID, includeDisabled: false) == nil,
                   TISEnableInputSource(weType) != noErr {
                    throw RoutingError.selectSource
                }
                guard TISSelectInputSource(weType) == noErr else { throw RoutingError.selectSource }
                previousSource = source
            }
        } catch {
            _ = restore()
            throw error
        }
    }

    static var weTypeInstalled: Bool { source(withID: weTypeID, includeDisabled: true) != nil }

    static var dictationShortcutEnabled: Bool {
        let hotkeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        let dictation = hotkeys?["164"] as? [String: Any]
        return dictation?["enabled"] as? Bool ?? false
    }

    var changesSystemSettings: Bool { previousInput != nil || previousSource != nil }

    var isReady: Bool {
        Self.defaultInput() == targetInput && Self.currentSourceID() == Self.weTypeID
    }

    /// A changed microphone or input source is treated as a new user selection.
    @discardableResult
    func restore() -> Bool {
        var restored = true
        let currentInput = Self.defaultInput()
        if let previousInput, currentInput == targetInput {
            do { try Self.selectInput(previousInput) }
            catch { restored = false }
        }
        self.previousInput = nil

        let currentSource = Self.currentSourceID()
        if let previousSource, currentSource == Self.weTypeID {
            if let source = Self.source(withID: previousSource, includeDisabled: false) {
                if TISSelectInputSource(source) != noErr { restored = false }
            } else {
                restored = false
            }
        }
        self.previousSource = nil
        return restored
    }

    private static var inputAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultInput() -> AudioDeviceID? {
        var address = inputAddress
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private static func selectInput(_ device: AudioDeviceID) throws {
        var address = inputAddress
        var value = device
        let size = UInt32(MemoryLayout.size(ofValue: value))
        let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, size, &value)
        guard status == noErr else { throw RoutingError.selectInput(status) }
    }

    private static func currentSourceID() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(property).takeUnretainedValue() as String
    }

    private static func source(withID id: String, includeDisabled: Bool) -> TISInputSource? {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let result = TISCreateInputSourceList(filter, includeDisabled) else { return nil }
        let list = result.takeRetainedValue() as NSArray
        guard let first = list.firstObject else { return nil }
        let inputSource = first as! TISInputSource
        return inputSource
    }

    private enum RoutingError: LocalizedError {
        case readInput, readSource, weTypeMissing, selectSource, selectInput(OSStatus)

        var errorDescription: String? {
            switch self {
            case .readInput: return "无法读取 macOS 当前的默认麦克风"
            case .readSource: return "无法读取 macOS 当前的输入法"
            case .weTypeMissing: return "找不到微信输入法，请确认已在这台 Mac 安装"
            case .selectSource: return "无法切换到微信输入法，请检查 macOS 的输入法设置"
            case .selectInput(let code): return "无法将回环设备设为录音输入（\(code)）"
            }
        }
    }
}
