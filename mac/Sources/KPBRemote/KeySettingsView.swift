import SwiftUI

struct KeySettingsView: View {
    private enum SingleKeyChoice: Hashable {
        case preset(RemoteAction)
        case custom
    }

    @ObservedObject var model: RemoteModel
    let isVisible: Bool
    @AppStorage("keyModelFinish") private var finish = KeyModelFinish.atomsWhite
    @State private var selected = KPBKey.a
    @State private var showModel = true
    @State private var angle = KeyModelAngle.front
    @State private var cameraRequest = UUID()
    @State private var modelReady = false
    @State private var modelError: String?
    @State private var simulatedKey: KPBKey?
    @State private var demo: Task<Void, Never>?
    @State private var confirmRestoreLayout = false
    @State private var showsEqualGuide = false
    @State private var shortcutKey: KPBKey?
    @State private var showsChordEditor = false
    @State private var draftChord: KPBChord?
    @State private var selectedChordID: String?
    @State private var confirmRemoveChord = false

    private let frontKeys: [KPBKey] = [.up, .down, .left, .right, .a, .b, .x, .y, .start, .select]
    private let shoulderKeys: [KPBKey] = [.l1, .r1, .l2, .r2, .custom1, .custom2]
    private let systemKeys: [KPBKey] = [.aya, .equal, .volumeDown, .volumeUp, .power]
    private let commonActions: [RemoteAction] = [.returnKey, .tab, .escape, .backspace, .copy, .paste, .undo, .redo]

    var body: some View {
        HSplitView {
            keyPanel
                .frame(minWidth: 430, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            inspector
                .frame(minWidth: 260, idealWidth: 285, maxWidth: 340, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: wantsKeyPreview, initial: true) { _, visible in
            model.setKeyPreviewVisible(visible)
        }
        .onChange(of: model.keyPreview.lastPress) { _, press in
            guard let press, wantsKeyPreview else { return }
            switch press.key {
            case .l1, .l2, .r1, .r2: angle = .rear
            case .a, .b, .x, .y, .up, .down, .left, .right, .start, .select, .aya, .equal: angle = .front
            case .custom1, .custom2: angle = .left
            case .volumeDown, .volumeUp, .power: angle = .right
            }
        }
        .onChange(of: angle) { _, _ in cameraRequest = UUID() }
        .onChange(of: selected) { _, _ in selectedChordID = nil }
        .onChange(of: showModel) { _, enabled in
            modelReady = false
            modelError = nil
            if !enabled { resetDemo() }
        }
        .onDisappear {
            model.setKeyPreviewVisible(false)
            resetDemo()
        }
        .onChange(of: isVisible) { _, visible in
            if !visible { resetDemo() }
        }
        .sheet(isPresented: $showsEqualGuide) {
            EqualKeyGuideView(dismiss: { showsEqualGuide = false }, openSettings: {
                model.openEqualKeySetup()
                showsEqualGuide = false
            })
        }
        .sheet(isPresented: $showsChordEditor) {
            ChordEditorView(existingChords: model.configurableChords,
                            dismiss: { showsChordEditor = false }, onSave: model.upsertChord)
        }
        .sheet(item: $draftChord) { chord in
            ChordEditorView(draft: chord, existingChords: model.configurableChords,
                            dismiss: { draftChord = nil }, onSave: model.upsertChord)
        }
        .sheet(item: $shortcutKey) { key in
            SingleKeyShortcutEditor(key: key, shortcut: model.customShortcut(for: key), dismiss: { shortcutKey = nil }) {
                model.setCustomShortcut($0, for: key)
            }
        }
    }

    private var keyPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Picker("键位视图", selection: $showModel) {
                    Text("3D 模型").tag(true)
                    Text("列表").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
                .accessibilityIdentifier("key-view-mode")
                Spacer()
                if showModel {
                    finishMenu
                }
                Button("演示 R1") { showR1Demo() }
                    .disabled(!modelReady || !showModel || demo != nil || model.recording)
                    .accessibilityIdentifier("preview-r1-button")
                    .help("预览 R1 键帽下压和回弹")
            }

            if showModel {
                modelStage
                HStack {
                    Picker("机身角度", selection: $angle) {
                        ForEach(KeyModelAngle.allCases) { pose in Text(pose.title).tag(pose) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 360)
                    .disabled(!modelReady)
                    .accessibilityIdentifier("model-angle")
                    Spacer()
                }
                Text("拖动旋转，滚动缩放；点选按键后在右侧编辑。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                keyList
            }
        }
        .padding(20)
    }

    private var finishMenu: some View {
        Menu(finish.title) {
            Picker("机身配色", selection: $finish) {
                ForEach(KeyModelFinish.allCases) { color in Text(color.title).tag(color) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .fixedSize()
        .accessibilityLabel("机身配色")
        .accessibilityValue(finish.title)
        .accessibilityIdentifier("model-finish")
        .help("机身配色")
    }

    private var modelStage: some View {
        ZStack {
            KeyModelView(selection: $selected, finish: finish, angle: angle, cameraRequest: cameraRequest,
                         held: activeModelKeys, pulses: model.keyPreview.pulses,
                         keysReset: model.keyPreview.resetID) { error in
                modelReady = error == nil
                modelError = error
            }
            if !modelReady {
                VStack(spacing: 10) {
                    if modelError == nil { ProgressView().controlSize(.small) }
                    Text(modelError ?? "正在加载掌机模型…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if modelError != nil { Button("切换到列表") { showModel = false } }
                }
                .padding(20)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .frame(minHeight: 300, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.primary.opacity(0.08))
        }
    }

    private var keyList: some View {
        List(selection: Binding<KPBKey?>(get: { selected }, set: { key in
            if let key { selected = key }
        })) {
            Section("正面按键") { rows(frontKeys) }
            Section("肩键与自定义键") { rows(shoulderKeys) }
            Section("掌机系统键") { rows(systemKeys) }
        }
        .listStyle(.inset)
        .accessibilityIdentifier("key-list")
    }

    private func rows(_ keys: [KPBKey]) -> some View {
        ForEach(keys) { key in
            LabeledContent(key.title) {
                Text(key.systemReserved ? "由掌机处理" : model.actionTitle(for: key))
                    .foregroundStyle(.secondary)
            }
            .tag(key)
            .accessibilityLabel("\(key.title)，\(key.systemReserved ? "由掌机处理" : model.actionTitle(for: key))")
        }
    }

    private var activeModelKeys: [KPBKey] {
        model.keyPreview.held.union([simulatedKey].compactMap { $0 })
            .sorted { $0.rawValue < $1.rawValue }
    }

    private var wantsKeyPreview: Bool { isVisible && showModel && modelReady }

    private var selectedAction: Binding<SingleKeyChoice> {
        Binding(get: {
            model.customShortcut(for: selected) == nil ? .preset(model.action(for: selected)) : .custom
        }, set: { choice in
            switch choice {
            case .preset(let action): model.setAction(action, for: selected)
            case .custom: shortcutKey = selected
            }
        })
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

    private var inspector: some View {
        Form {
            Section {
                selectedKeySummary
                if activeModelKeys.contains(selected) {
                    Label("实体键已按下", systemImage: "checkmark.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.green)
                }
                mapping
            }

            if !selected.systemReserved {
                Section {
                    combos
                } header: {
                    Text("组合键")
                } footer: {
                    Text("关闭仅暂停使用；选中组合后可编辑或移除。")
                }
            }

            Section {
                Button("恢复推荐键位…", role: .destructive) { confirmRestoreLayout = true }
                    .disabled(model.recording)
                    .confirmationDialog("恢复推荐键位？", isPresented: $confirmRestoreLayout, titleVisibility: .visible) {
                        Button("恢复", role: .destructive) { model.restoreRecommendedLayout() }
                    } message: {
                        Text("将使用推荐动作、组合键和 R1 语音键。")
                    }
            }
        }
        .formStyle(.grouped)
    }

    private var selectedKeySummary: some View {
        HStack(spacing: 12) {
            Text(selected.title)
                .font(.system(size: selected.title.count > 4 ? 13 : 20, weight: .semibold, design: .rounded))
                .foregroundStyle(RemoteTheme.accentText)
                .frame(minWidth: 52, minHeight: 44)
                .padding(.horizontal, 8)
                .background(RemoteTheme.accentSurface, in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(RemoteTheme.accent.opacity(0.18))
                }
            VStack(alignment: .leading, spacing: 3) {
                Text("当前按键")
                    .font(.headline)
                Text(selected == model.voiceKey ? "语音键 · \(selectedGroupTitle)" : selectedGroupTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("selected-key-title")
    }

    private var selectedGroupTitle: String {
        if frontKeys.contains(selected) { return "正面按键" }
        if shoulderKeys.contains(selected) { return "肩键与自定义键" }
        return "掌机系统键"
    }

    @ViewBuilder private var mapping: some View {
        if selected.systemReserved {
            Text("这个按键由掌机处理，无需在 Mac 上配置。")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else if selected == model.voiceKey {
            Label(model.actionTitle(for: selected), systemImage: "mic")
            Text("在另一个键上选择「按住说话」即可更换语音键。")
                .font(.callout)
                .foregroundStyle(.secondary)
            if selected == .equal {
                Button("查看等号键设置") { showsEqualGuide = true }
                    .font(.callout)
                    .accessibilityIdentifier("equal-key-guide")
            }
        } else {
            Picker("单键动作", selection: selectedAction) {
                Text("未分配").tag(SingleKeyChoice.preset(.none))
                Section("常用") {
                    ForEach(commonActions) { action in Text(action.title).tag(SingleKeyChoice.preset(action)) }
                    Text(model.customShortcut(for: selected)?.title ?? "自定义快捷键…").tag(SingleKeyChoice.custom)
                }
                Section("其他动作") {
                    ForEach(RemoteAction.allCases.filter {
                        $0 != .none && !$0.isMouseAction && !commonActions.contains($0) &&
                            ($0 != .modifier || selected == .select || selected == .start)
                    }) { action in
                        Text(action.title).tag(SingleKeyChoice.preset(action))
                    }
                }
                Section("鼠标") {
                    ForEach(RemoteAction.allCases.filter(\.isMouseAction)) { action in
                        Text(action.title).tag(SingleKeyChoice.preset(action))
                    }
                }
            }
            .disabled(model.recording)
            .accessibilityIdentifier("key-action-picker")
            if model.customShortcut(for: selected) != nil {
                Button("编辑快捷键…") { shortcutKey = selected }
                    .disabled(model.recording)
                    .accessibilityIdentifier("edit-key-shortcut")
            }
            if model.action(for: selected).mouseDirection != nil {
                Text("按住移动，松开停止。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if model.action(for: selected) == .backspace {
                Text("轻点退格，按住连续删除。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var combos: some View {
        Group {
            if showsSelectionShortcut {
                LabeledContent(RemoteModel.selectionShortcut, value: "拖选文字")
            }
            ForEach(model.chords(for: selected), content: chordRow)
            HStack {
                Button {
                    draftChord = nil
                    showsChordEditor = true
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 24, height: 20)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(RemoteTheme.accentText)
                .help("添加组合键")
                .accessibilityLabel("添加组合键")
                .accessibilityIdentifier("add-chord")
                Button(role: .destructive) {
                    confirmRemoveChord = true
                } label: {
                    Image(systemName: "minus")
                        .frame(width: 24, height: 20)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(RemoteTheme.accentText)
                .disabled(selectedChord == nil)
                .help("移除选中的组合键")
                .accessibilityLabel("移除组合键")
                .accessibilityIdentifier("remove-chord")
                .confirmationDialog("移除这个组合键？", isPresented: $confirmRemoveChord, titleVisibility: .visible) {
                    Button("移除", role: .destructive) {
                        if let selectedChord { model.removeChord(selectedChord) }
                        selectedChordID = nil
                    }
                } message: {
                    Text("移除后不再显示。之后可以重新添加；默认组合也可通过恢复推荐键位还原。")
                }
                Spacer()
                Button("编辑…") {
                    draftChord = selectedChord
                }
                .disabled(selectedChord == nil)
                .accessibilityIdentifier("edit-chord")
            }
        }
    }

    private func chordRow(_ chord: KPBChord) -> some View {
        let isSelected = selectedChordID == chord.id
        let textColor = isSelected ? RemoteTheme.onAccent : .primary
        return HStack(spacing: 8) {
            Text(chord.title)
                .foregroundStyle(textColor)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: 4)
            Text(chord.actionTitle)
                .foregroundStyle(isSelected ? textColor : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Toggle("", isOn: Binding(
                get: { model.isChordEnabled(chord) },
                set: { model.setChordEnabled(chord, enabled: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(isSelected ? RemoteTheme.onAccent : RemoteTheme.accent)
            .accessibilityIdentifier("chord-toggle-\(chord.id)")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(isSelected ? RemoteTheme.signal : .clear,
                    in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture { selectedChordID = chord.id }
        .accessibilityIdentifier("chord-row-\(chord.id)")
    }

    private var selectedChord: KPBChord? {
        model.chords(for: selected).first { $0.id == selectedChordID }
    }

    private var showsSelectionShortcut: Bool {
        model.canUseSelectionDrag && selected == .a
    }
}
