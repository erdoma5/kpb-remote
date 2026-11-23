import SwiftUI

struct KeySettingsView: View {
    @ObservedObject var model: RemoteModel
    let isVisible: Bool
    @State private var selected = KPBKey.a
    @State private var showModel = true
    @State private var angle = KeyModelAngle.front
    @State private var cameraRequest = UUID()
    @State private var modelReady = false
    @State private var modelError: String?
    @State private var simulatedKey: KPBKey?
    @State private var demo: Task<Void, Never>?
    @State private var showRear = false
    @State private var confirmRestoreLayout = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            keyPanel
                .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
            inspector
                .frame(width: 248)
        }
        .onChange(of: model.lastKey) { _, key in
            guard let key else { return }
            switch key {
            case .l1, .l2, .r1, .r2: showRear = true
            case .a, .b, .x, .y, .up, .down, .left, .right, .start, .select, .aya, .equal:
                showRear = false
            default: break
            }
        }
        .onChange(of: angle) { _, _ in cameraRequest = UUID() }
        .onChange(of: showModel) { _, enabled in
            if enabled {
                modelReady = false
                modelError = nil
            } else {
                resetDemo()
            }
        }
        .onDisappear(perform: resetDemo)
        .onChange(of: isVisible) { _, visible in
            if !visible { resetDemo() }
        }
    }

    private var keyPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("KONKR Pocket BLOCK").font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 6)
                Picker("键位视图", selection: $showModel) {
                    Text("3D").tag(true)
                    Text("简图").tag(false)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 104)
                .accessibilityIdentifier("key-view-mode")
            }
            if showModel {
                modelStage
                HStack {
                    Picker("机身角度", selection: $angle) {
                        ForEach(KeyModelAngle.allCases) { pose in Text(pose.title).tag(pose) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 230)
                    .disabled(!modelReady)
                    .accessibilityIdentifier("model-angle")
                    Spacer(minLength: 8)
                    Button {
                        showR1Demo()
                    } label: {
                        Label("演示 R1", systemImage: "play.circle")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!modelReady || demo != nil || model.recording)
                    .accessibilityIdentifier("preview-r1-button")
                    .help("预览键帽下压和回弹")
                }
                Text("拖动旋转，滚动缩放")
                    .font(.caption)
                    .foregroundStyle(RemoteAppearance.muted)
            } else {
                Picker("机身视图", selection: $showRear) {
                    Text("正面").tag(false)
                    Text("背面").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                device
                Grid(horizontalSpacing: 6, verticalSpacing: 5) {
                    GridRow { key(.custom1); key(.custom2); key(.power) }
                    GridRow { key(.volumeDown); key(.volumeUp); Color.clear.frame(height: 24) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("侧键")
                Spacer(minLength: 0)
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .remoteCard(padding: 13)
    }

    private var modelStage: some View {
        ZStack {
            KeyModelView(selection: $selected, angle: angle, cameraRequest: cameraRequest,
                         held: activeModelKeys, pulse: model.previewPulse) { error in
                modelReady = error == nil
                modelError = error
            }
            if !modelReady {
                VStack(spacing: 9) {
                    if modelError == nil { ProgressView().controlSize(.small) }
                    Text(modelError ?? "正在加载掌机模型…")
                        .font(.callout).foregroundStyle(RemoteAppearance.muted)
                    if modelError != nil { Button("切换到简图") { showModel = false } }
                }
                .padding(14)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .frame(minHeight: 245, maxHeight: .infinity)
        .background(RemoteAppearance.inset)
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    private var activeModelKeys: [KPBKey] {
        model.previewHeldKeys.union([model.previewHeldKey, simulatedKey].compactMap { $0 })
            .sorted { $0.rawValue < $1.rawValue }
    }

    private var selectedAction: Binding<RemoteAction> {
        Binding(get: { model.action(for: selected) }, set: { model.setAction($0, for: selected) })
    }

    private func showR1Demo() {
        guard demo == nil, modelReady, showModel else { return }
        selected = .r1
        angle = .rear
        cameraRequest = UUID()
        demo = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(360))
                simulatedKey = .r1
                try await Task.sleep(for: .milliseconds(440))
            } catch {}
            simulatedKey = nil
            demo = nil
        }
    }

    private func resetDemo() {
        demo?.cancel()
        simulatedKey = nil
    }

    private var device: some View {
        VStack(spacing: 7) {
            if showRear {
                HStack(spacing: 5) { key(.r1); key(.r2); key(.l2); key(.l1) }
                Spacer()
                Image(systemName: "gamecontroller").font(.system(size: 38, weight: .ultraLight))
                    .foregroundStyle(RemoteAppearance.muted)
                    .accessibilityHidden(true)
                Spacer()
            } else {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(alignment: .center) {
                        Image(systemName: "gamecontroller").font(.title2).foregroundStyle(.secondary)
                    }
                    .frame(height: 65)
                    .accessibilityHidden(true)
                HStack(spacing: 13) {
                    diamond(top: .up, left: .left, right: .right, bottom: .down)
                    diamond(top: .x, left: .y, right: .a, bottom: .b)
                }
                Grid(horizontalSpacing: 5, verticalSpacing: 4) {
                    GridRow { key(.start); key(.select); key(.aya); key(.equal) }
                }
            }
        }
        .padding(9)
        .frame(height: 220)
        .background(RemoteAppearance.inset, in: RoundedRectangle(cornerRadius: 12))
    }

    private func diamond(top: KPBKey, left: KPBKey, right: KPBKey, bottom: KPBKey) -> some View {
        Grid(horizontalSpacing: 2, verticalSpacing: 1) {
            GridRow { Color.clear; key(top); Color.clear }
            GridRow { key(left); Color.clear; key(right) }
            GridRow { Color.clear; key(bottom); Color.clear }
        }
        .frame(height: 79)
    }

    private func key(_ key: KPBKey) -> some View {
        let action = model.action(for: key)
        return Button {
            selected = key
        } label: {
            Text(key.title)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .frame(maxWidth: .infinity, minHeight: 23)
        }
        .buttonStyle(KeyButtonStyle(selected: selected == key, voice: action == .voice, recentlyPressed: model.lastKey == key))
        .accessibilityLabel("\(key.title)，\(key.systemReserved ? "掌机保留" : action.title)")
        .help(key.systemReserved ? "由掌机处理" : action.title)
    }


    private var inspector: some View {
        ViewThatFits(in: .vertical) {
            inspectorCard
            ScrollView { inspectorCard }
        }
    }

    private var inspectorCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            selectedHeading
            Divider()
            mapping
            if showsSelectionShortcut || !model.chords(for: selected).isEmpty {
                Divider()
                combos
            }
            Divider()
            Button("恢复推荐键位") { confirmRestoreLayout = true }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(RemoteAppearance.muted)
                .frame(minHeight: 20)
                .disabled(model.recording)
                .confirmationDialog("恢复推荐键位？", isPresented: $confirmRestoreLayout, titleVisibility: .visible) {
                    Button("恢复", role: .destructive) { model.restoreRecommendedLayout() }
                } message: {
                    Text("将使用推荐动作、组合键和 R1 语音键。")
                }
        }
        .remoteCard(padding: 15)
    }

    private var selectedHeading: some View {
        HStack(spacing: 10) {
            Text(selected.title)
                .font(.system(size: 19, weight: .semibold, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, 6)
                .frame(minWidth: 40, maxWidth: 69, minHeight: 40)
                .foregroundStyle(RemoteAppearance.accent)
                .background(RemoteAppearance.selected, in: RoundedRectangle(cornerRadius: 9))
                .accessibilityIdentifier("selected-key-title")
            VStack(alignment: .leading, spacing: 3) {
                Text(selected == model.voiceKey ? "语音键" : (selected.systemReserved ? "掌机保留键" : "当前选中"))
                    .font(.system(size: 13, weight: .semibold))
                if activeModelKeys.contains(selected) {
                    Text("已按下").font(.caption).foregroundStyle(RemoteAppearance.accent)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var mapping: some View {
        if selected.systemReserved {
            Text("这个按键由掌机处理。").font(.callout).foregroundStyle(RemoteAppearance.muted)
        } else if selected == model.voiceKey {
            VStack(alignment: .leading, spacing: 7) {
                Label(model.actionTitle(for: selected), systemImage: "mic")
                    .font(.callout.weight(.semibold))
                Text("在另一个键上选「按住说话」即可更换语音键。")
                    .font(.callout).foregroundStyle(RemoteAppearance.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            VStack(alignment: .leading, spacing: 9) {
                Picker("单键动作", selection: selectedAction) {
                    ForEach(RemoteAction.allCases.filter {
                        !$0.isMouseAction && !$0.chordOnly && ($0 != .modifier || selected == .select || selected == .start)
                    }) { action in
                        Text(action.title).tag(action)
                    }
                    Section("鼠标") {
                        ForEach(RemoteAction.allCases.filter(\.isMouseAction)) { action in
                            Text(action.title).tag(action)
                        }
                    }
                }
                .disabled(model.recording)
                .accessibilityIdentifier("key-action-picker")
                if selected == .a && model.canUseAScroll {
                    Toggle("按住 A + 方向键滚动", isOn: $model.aScrollEnabled)
                        .disabled(model.recording)
                        .accessibilityIdentifier("a-scroll-toggle")
                        .help("方向键滚动指针所在的页面。轻按 A 执行上方动作。")
                }
                if model.action(for: selected).mouseDirection != nil {
                    Text("按住移动，松开停止。").font(.callout).foregroundStyle(RemoteAppearance.muted)
                }
                if model.action(for: selected) == .backspace {
                    Text("轻点退格，按住连续删除。").font(.callout).foregroundStyle(RemoteAppearance.muted)
                }
            }
        }
    }

    private var combos: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("组合键").font(.caption.weight(.semibold)).foregroundStyle(RemoteAppearance.muted)
            if showsSelectionShortcut {
                VStack(alignment: .leading, spacing: 3) {
                    Text(RemoteModel.selectionShortcut)
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                        .foregroundStyle(RemoteAppearance.accent)
                    Text("按住 A 和 B，移动方向键拖选文字。").font(.callout)
                }
            }
            ForEach(model.chords(for: selected)) { chord in
                VStack(alignment: .leading, spacing: 3) {
                    Text(chord.title).font(.system(.caption, design: .monospaced).weight(.semibold))
                        .foregroundStyle(RemoteAppearance.accent)
                    Text(chord.action.title).font(.callout)
                }
            }
        }
    }

    private var showsSelectionShortcut: Bool {
        model.canUseSelectionDrag && (selected == .a || selected == .b)
    }
}

private struct KeyButtonStyle: ButtonStyle {
    let selected: Bool
    let voice: Bool
    let recentlyPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(selected ? RemoteAppearance.accent : RemoteAppearance.ink)
            .background(selected ? RemoteAppearance.selected : RemoteAppearance.surface,
                        in: RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(voice || selected || recentlyPressed ? RemoteAppearance.accent : RemoteAppearance.border)
            }
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
