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
        Form {
            Section("桌面共享") {
                Toggle("允许已配对的 KPB 查看桌面", isOn: Binding(get: { screen.allowed }, set: { screen.setAllowed($0) }))
                    .accessibilityIdentifier("desktop-sharing-toggle")
                LabeledContent("状态") {
                    RemoteStatusValue(
                        title: screen.status,
                        systemImage: screen.active ? "checkmark.circle.fill" : screen.allowed ? "checkmark.circle" : "circle",
                        color: screen.active ? .green : screen.allowed ? RemoteTheme.accent : .secondary
                    )
                }
                .accessibilityIdentifier("screen-status")
            }

            Section("共享来源") {
                displaySettings
            }

            Section {
                DisclosureGroup("指定窗口", isExpanded: $showsAdvanced) {
                    windowSettings
                }
                .onChange(of: showsAdvanced) { _, expanded in
                    if expanded { screen.refreshSources() }
                }
            } footer: {
                Text("整屏模式可用 L2 / R2 切换显示器。指定窗口模式会固定共享同一个窗口。")
            }
        }
        .remoteSettingsPage()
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
        VStack(alignment: .leading, spacing: 10) {
            Picker("窗口", selection: windowSelection) {
                Text("使用整块显示器").tag(nil as ScreenSource?)
                if screen.selected.isWindow && !selectionIsAvailable {
                    Text("所选窗口不可用").tag(Optional(screen.selected))
                }
                ForEach(windows) { choice in Text(choice.name).tag(Optional(choice.id)) }
            }
            .accessibilityIdentifier("desktop-window-picker")
            Button("刷新窗口列表") { screen.refreshSources() }
        }
        .padding(.vertical, 4)
        .disabled(!screen.allowed)
    }
}

struct VoiceSettingsView: View {
    @ObservedObject var model: RemoteModel
    @State private var confirmBlackHoleSetup = false

    private var audioBusy: Bool { model.recording || model.testingAudio || model.settingUpBlackHole }

    var body: some View {
        Form {
            Section {
                Picker("语音工具", selection: $model.voiceTool) {
                    ForEach(VoiceTool.allCases) { tool in Text(tool.title).tag(tool) }
                }
                .disabled(model.recording)
                .accessibilityIdentifier("voice-tool")
                Toggle("短按语音键发送", isOn: $model.voiceTapToSend)
                    .disabled(model.recording)
                    .accessibilityIdentifier("voice-tap-to-send")
                    .help("轻按 \(model.voiceKey.title) 后，向当前输入框发送一次回车。")
                Picker("回环设备", selection: $model.audioDeviceID) {
                    Text("选择设备").tag("")
                    ForEach(model.devices) { device in Text(device.name).tag(device.id) }
                }
                .disabled(audioBusy)
                .accessibilityIdentifier("audio-device")
            } header: {
                Text("语音输入")
            } footer: {
                Text(voiceSetupHint)
            }

            if model.dictationShortcutEnabled {
                Section("听写快捷键冲突") {
                    Text("macOS 听写快捷键已启用，可能与 \(model.voiceKey.title) 的 Fn 长按冲突。请在系统设置 → 键盘 → 听写中关闭听写快捷键，或改用其他快捷键。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("打开键盘设置") { model.openKeyboardSettings() }
                }
            }

            Section {
                LabeledContent("回环状态") {
                    RemoteStatusValue(
                        title: model.blackHoleReady ? "BlackHole 2ch 已就绪" : "尚未检测到 BlackHole 2ch",
                        systemImage: model.blackHoleReady ? "checkmark.circle.fill" : "circle",
                        color: model.blackHoleReady ? .green : .secondary
                    )
                }
                HStack(spacing: 12) {
                    Button {
                        model.testAudio()
                    } label: {
                        Label("发送测试音", systemImage: "speaker.wave.2")
                    }
                    .disabled(audioBusy || model.audioDeviceID.isEmpty)
                    .accessibilityIdentifier("test-audio")
                    Button("刷新设备") { model.refreshDevices() }
                        .disabled(audioBusy)
                }
                if !model.blackHoleReady {
                    Button(model.settingUpBlackHole ? "正在设置 BlackHole 2ch…" : "设置 BlackHole 2ch…") {
                        confirmBlackHoleSetup = true
                    }
                    .disabled(audioBusy)
                    .confirmationDialog("设置 BlackHole 2ch", isPresented: $confirmBlackHoleSetup, titleVisibility: .visible) {
                        Button("继续") { model.setUpBlackHole() }
                    } message: {
                        Text("会按需安装官方驱动并重新加载 macOS 音频服务。需要管理员确认，通话和录音可能短暂中断。")
                    }
                }
            } header: {
                Text("设备检测")
            } footer: {
                Text("测试音用于确认回环设备的输入电平。长按语音键录入，松手后文字留在草稿。")
            }
        }
        .remoteSettingsPage()
    }

    private var voiceSetupHint: String {
        if model.audioDeviceID.isEmpty { return "先选择回环设备，把 KPB 的声音交给语音工具。" }
        if model.voiceTool == .manual { return "语音工具使用长按 Fn，麦克风选择相同的回环设备。" }
        if !model.weTypeAvailable { return "尚未检测到微信输入法。安装后可返回这里刷新。" }
        return "按住语音键时按需切换微信输入法和回环麦克风；已经配置正确时直接录音，结束后恢复。"
    }
}

struct ConnectionSettingsView: View {
    @ObservedObject var model: RemoteModel
    @Binding var showsPairing: Bool
    @State private var showsManualConnection = false
    @State private var copiedCode = false

    var body: some View {
        Form {
            Section("使用 A / B / X / Y 快速配对") {
                LabeledContent("连接状态") {
                    RemoteStatusValue(
                        title: model.connected ? "KPB 已连接" : "尚未连接",
                        systemImage: model.connected ? "checkmark.circle.fill" : "circle",
                        color: model.connected ? .green : .secondary
                    )
                }
                Text("确保两台设备连接同一 Wi-Fi，在 KPB 上选择「配对附近的 Mac」，再按下这里显示的 6 个按键。输入正确后会自动完成配对。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if !model.connected {
                    Button {
                        showsPairing = true
                    } label: {
                        Label("显示配对按键", systemImage: "gamecontroller")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.listening)
                    .accessibilityIdentifier("quick-pairing")
                }
            }

            Section {
                DisclosureGroup("手动连接", isExpanded: $showsManualConnection) {
                    manualConnection
                }
                .accessibilityIdentifier("manual-connection")
            } footer: {
                Text("仅在网络无法自动发现 Mac 时使用。")
            }
        }
        .remoteSettingsPage()
    }

    private var manualConnection: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                Button("更换配对码") { copiedCode = false; model.changePairingCode() }
                    .disabled(model.recording)
            }
        }
        .padding(.vertical, 4)
    }
}

struct QuickPairingSheet: View {
    @StateObject private var pairing = QuickPairing()
    let approve: (QuickPairing) -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            if pairing.finished {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
            } else {
                Image(nsImage: RemoteTheme.applicationIcon)
                    .resizable()
                    .frame(width: 58, height: 58)
                    .accessibilityHidden(true)
            }
            Text("用 A / B / X / Y 配对")
                .font(.title2.weight(.semibold))
            Text(pairing.status)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if !pairing.sequence.isEmpty {
                Text("使用 KPB 的实体按键，依次按下这 6 个按键")
                    .font(.callout.weight(.medium))
                keys(pairing.sequence)
                Text("输入正确后会自动完成配对，无需再次确认。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if pairing.finished {
                Label("配对完成", systemImage: "checkmark")
                    .foregroundStyle(.green)
            } else {
                ProgressView()
                    .controlSize(.small)
                Text("在 KPB 上选择「配对附近的 Mac」并选中这台电脑。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack {
                if !pairing.finished { Button("重新开始") { pairing.start() } }
                Spacer()
                Button("取消", role: .cancel, action: dismiss)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(width: 480)
        .onAppear { pairing.start() }
        .onDisappear { pairing.stop() }
        .onChange(of: pairing.verification) { _, verification in
            if !verification.isEmpty { approve(pairing) }
        }
        .onChange(of: pairing.finished) { _, finished in
            if finished { dismiss() }
        }
    }

    private func keys(_ sequence: [String]) -> some View {
        HStack(spacing: 10) {
            ForEach(sequence.indices, id: \.self) { index in
                Text(sequence[index])
                    .font(.title2.monospaced().weight(.semibold))
                    .foregroundStyle(RemoteTheme.accentText)
                    .frame(width: 46, height: 52)
                    .background(RemoteTheme.accentSurface, in: RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(RemoteTheme.accent.opacity(0.18))
                    }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("配对按键 \(sequence.joined(separator: "，"))")
    }
}
