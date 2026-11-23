import ApplicationServices
import SwiftUI

struct ScreenSettingsView: View {
    @ObservedObject var screen: ScreenBroadcast
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsAdvanced = false

    private var displays: [ScreenChoice] { screen.choices.filter { !$0.id.isWindow } }
    private var windows: [ScreenChoice] { screen.choices.filter { $0.id.isWindow } }
    private var selectionIsAvailable: Bool { screen.choices.contains { $0.id == screen.selected } }

    private var displaySelection: Binding<ScreenSource?> {
        Binding(get: { screen.selected.isWindow ? nil : screen.selected }, set: { selection in
            if let selection { screen.selected = selection }
        })
    }

    private var windowSelection: Binding<ScreenSource?> {
        Binding(get: { screen.selected.isWindow ? screen.selected : nil }, set: { selection in
            screen.selected = selection ?? .mainDisplay
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    RemoteCardHeading(title: "桌面共享", detail: "允许已配对的掌机查看和操作。", symbol: "display")
                    Spacer()
                    Toggle("桌面共享", isOn: Binding(get: { screen.allowed }, set: { screen.setAllowed($0) }))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityIdentifier("desktop-sharing-toggle")
                }
                Divider()
                Label(screen.status, systemImage: screen.active ? "dot.radiowaves.left.and.right" : "info.circle")
                    .font(.callout)
                    .foregroundStyle(screen.active ? RemoteAppearance.accent : RemoteAppearance.muted)
                    .accessibilityIdentifier("screen-status")
            }
            .remoteCard()

            VStack(alignment: .leading, spacing: 13) {
                Text("共享来源").font(.headline).accessibilityAddTraits(.isHeader)
                displaySettings
                if displays.count > 1 && !screen.selected.isWindow {
                    Toggle("切换 App 时跟随显示器", isOn: $screen.followsAppDisplay)
                        .disabled(!screen.allowed)
                }
                Divider()
                DisclosureGroup("高级选项", isExpanded: $showsAdvanced) {
                    windowSettings.padding(.top, 12)
                }
                .onChange(of: showsAdvanced) { _, expanded in
                    if expanded { screen.refreshSources() }
                }
            }
            .remoteCard()
        }
        .onAppear { screen.refreshSources() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { screen.refreshSources() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screen.refreshSources()
        }
    }

    @ViewBuilder private var displaySettings: some View {
        if displays.count > 1 || (!screen.selected.isWindow && !selectionIsAvailable) {
            Picker("显示器", selection: displaySelection) {
                if screen.selected.isWindow {
                    Text("使用指定窗口").tag(nil as ScreenSource?)
                } else if !selectionIsAvailable {
                    Text("所选显示器不可用").tag(Optional(screen.selected))
                }
                ForEach(displays) { choice in Text(choice.name).tag(Optional(choice.id)) }
            }
            .disabled(!screen.allowed)
            .accessibilityIdentifier("desktop-display-picker")
        } else if !screen.selected.isWindow, let main = displays.first {
            LabeledContent("显示器", value: main.name)
                .accessibilityIdentifier("desktop-main-display")
        }

        if screen.selected.isWindow {
            LabeledContent("所选窗口", value: windows.first { $0.id == screen.selected }?.name ?? "所选窗口不可用")
                .accessibilityIdentifier("desktop-selected-window")
            if displays.count == 1 {
                Button("改为共享主显示器") { screen.selected = .mainDisplay }
                    .disabled(!screen.allowed)
                    .accessibilityIdentifier("desktop-restore-main")
            }
        }
    }

    private var windowSettings: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker("指定窗口", selection: windowSelection) {
                Text("使用整块显示器").tag(nil as ScreenSource?)
                if screen.selected.isWindow && !selectionIsAvailable {
                    Text("所选窗口不可用").tag(Optional(screen.selected))
                }
                ForEach(windows) { choice in Text(choice.name).tag(Optional(choice.id)) }
            }
            .accessibilityIdentifier("desktop-window-picker")
            Button("刷新窗口列表") { screen.refreshSources() }
        }
        .disabled(!screen.allowed)
    }
}

struct VoiceSettingsView: View {
    @ObservedObject var model: RemoteModel
    @State private var confirmBlackHoleSetup = false

    private var audioBusy: Bool { model.recording || model.testingAudio || model.settingUpBlackHole }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 13) {
                RemoteCardHeading(title: "输入法与麦克风", detail: "按下语音键时，掌机的声音会交给选定的语音工具。",
                                  symbol: "waveform")
                Divider()
                Picker("语音工具", selection: $model.voiceTool) {
                    ForEach(VoiceTool.allCases) { tool in Text(tool.title).tag(tool) }
                }
                .disabled(model.recording)
                .accessibilityIdentifier("voice-tool")
                Picker("回环设备", selection: $model.audioDeviceID) {
                    Text("选择设备").tag("")
                    ForEach(model.devices) { device in Text(device.name).tag(device.id) }
                }
                .disabled(audioBusy)
                .accessibilityIdentifier("audio-device")
                Text(voiceSetupHint).font(.callout).foregroundStyle(RemoteAppearance.muted)
            }
            .remoteCard()

            VStack(alignment: .leading, spacing: 13) {
                RemoteCardHeading(title: "设备检测", detail: "播放测试音，检查所选回环设备。", symbol: "waveform.path")
                Divider()
                HStack(spacing: 7) {
                    Button("发送测试音") { model.testAudio() }
                        .buttonStyle(.borderedProminent)
                        .disabled(audioBusy || model.audioDeviceID.isEmpty)
                        .accessibilityIdentifier("test-audio")
                    Button("刷新设备") { model.refreshDevices() }
                        .disabled(audioBusy)
                }
                if !model.blackHoleReady {
                    Button(model.settingUpBlackHole ? "正在设置 BlackHole 2ch…" : "设置 BlackHole 2ch") {
                        confirmBlackHoleSetup = true
                    }
                    .disabled(audioBusy)
                    .confirmationDialog("设置 BlackHole 2ch", isPresented: $confirmBlackHoleSetup, titleVisibility: .visible) {
                        Button("继续") { model.setUpBlackHole() }
                    } message: {
                        Text("会按需安装官方驱动并重新加载 macOS 音频服务。需要管理员确认，通话和录音可能短暂中断。")
                    }
                }
            }
            .remoteCard()

            HStack {
                RemoteCardHeading(title: "辅助功能", detail: "用于发送键盘、鼠标和语音快捷键。", symbol: "lock.shield")
                Spacer()
                if AXIsProcessTrusted() {
                    RemotePill(title: "已授权", symbol: "checkmark")
                } else {
                    Button("授权辅助功能") { model.requestAccessibility() }
                        .accessibilityIdentifier("accessibility-permission")
                }
            }
            .remoteCard()
        }
    }

    private var voiceSetupHint: String {
        if model.audioDeviceID.isEmpty { return "先选回环设备，把 KPB 的声音送给输入法。" }
        if model.voiceTool == .manual { return "语音工具使用长按 Fn，麦克风选择相同的回环设备。" }
        if !model.weTypeAvailable { return "尚未检测到微信输入法。安装后可以返回这里刷新。" }
        return "按住语音键时自动切换到微信输入法和回环麦克风，结束后恢复。"
    }
}

struct ConnectionSettingsView: View {
    @ObservedObject var model: RemoteModel
    @Binding var showsPairing: Bool
    @State private var showsManualConnection = false
    @State private var copiedCode = false

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                RemoteCardHeading(title: model.connected ? "掌机已连接" : "配对新掌机",
                                  detail: model.connected ? "掌机可以使用已配置的键位。" : "在 KPB 上选择「配对附近的 Mac」。",
                                  symbol: model.connected ? "checkmark.circle" : "wifi")
                Spacer()
                if !model.connected {
                    Button("配对掌机") { showsPairing = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.listening)
                        .accessibilityIdentifier("quick-pairing")
                }
            }
            .remoteCard()

            DisclosureGroup("手动连接", isExpanded: $showsManualConnection) {
                manualConnection.padding(.top, 13)
            }
            .remoteCard()
            .accessibilityIdentifier("manual-connection")
        }
    }

    private var manualConnection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            LabeledContent("Mac 地址") {
                Text(model.addresses.isEmpty ? "连接 Wi-Fi 后刷新" : model.addresses)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
            }
            LabeledContent("端口", value: String(Wire.port))
            LabeledContent("配对码") {
                Text(model.pairingCode)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
            }
            HStack {
                Button(copiedCode ? "已复制" : "复制配对码") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.pairingCode, forType: .string)
                    copiedCode = true
                }
                Button("换配对码") { copiedCode = false; model.changePairingCode() }
                    .disabled(model.recording)
            }
        }
    }
}

struct QuickPairingSheet: View {
    @StateObject private var pairing = QuickPairing()
    let approve: (QuickPairing) -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            RemoteCardHeading(title: "配对掌机", detail: pairing.status, symbol: pairing.finished ? "checkmark" : "link")
            if !pairing.sequence.isEmpty {
                keys(pairing.sequence)
            } else if !pairing.verification.isEmpty {
                keys(pairing.verification)
            } else if !pairing.finished {
                Text("在 KPB 上点「配对附近的 Mac」。两台设备需要连接同一 Wi-Fi。")
                    .font(.callout)
                    .foregroundStyle(RemoteAppearance.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                if !pairing.finished { Button("重新开始") { pairing.start() } }
                Spacer()
                Button(pairing.finished ? "完成" : "关闭", action: dismiss)
                    .keyboardShortcut(.cancelAction)
                if !pairing.verification.isEmpty {
                    Button("序列一致，确认配对") { approve(pairing) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(22)
        .frame(width: 430)
        .foregroundStyle(RemoteAppearance.ink)
        .background(RemoteAppearance.canvas)
        .onAppear { pairing.start() }
        .onDisappear { pairing.stop() }
    }

    private func keys(_ sequence: [String]) -> some View {
        HStack(spacing: 8) {
            ForEach(sequence.indices, id: \.self) { index in
                Text(sequence[index])
                    .font(.title2.monospaced().weight(.semibold))
                    .foregroundStyle(RemoteAppearance.accent)
                    .frame(width: 39, height: 43)
                    .background(RemoteAppearance.inset, in: RoundedRectangle(cornerRadius: 9))
            }
        }
        .accessibilityElement(children: .combine)
    }
}
