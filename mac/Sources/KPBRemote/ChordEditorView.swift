import AppKit
import SwiftUI

struct ChordEditorView: View {
    let dismiss: () -> Void
    let onSave: (KPBChord, String?) -> Void
    private let draft: KPBChord?
    private let existingChords: [KPBChord]

    @State private var modifier = KPBKey.select
    @State private var key = KPBKey.b
    @State private var shortcut: KeyboardShortcut?
    @State private var outsideClickMonitor: Any?
    @State private var pendingChord: KPBChord?
    @State private var conflictingChord: KPBChord?
    @State private var confirmOverwrite = false

    init(draft: KPBChord? = nil, existingChords: [KPBChord], dismiss: @escaping () -> Void,
         onSave: @escaping (KPBChord, String?) -> Void) {
        self.draft = draft
        self.existingChords = existingChords
        self.dismiss = dismiss
        self.onSave = onSave
        if let draft {
            _modifier = State(initialValue: draft.modifier)
            _key = State(initialValue: draft.key)
            _shortcut = State(initialValue: draft.shortcut ?? draft.action.keyboardShortcut)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("KPB 组合键") {
                    Picker("修饰键", selection: $modifier) {
                        ForEach(KPBChord.modifierKeys) { key in Text(key.title).tag(key) }
                    }
                    .onChange(of: modifier) { _, newModifier in
                        if key == newModifier {
                            key = KPBChord.actionKeys(for: newModifier)[0]
                        }
                    }
                    Picker("动作键", selection: $key) {
                        ForEach(KPBChord.actionKeys(for: modifier)) { key in Text(key.title).tag(key) }
                    }
                }

                Section("Mac 快捷键") {
                    KeyboardShortcutFields(shortcut: $shortcut, defaultTitle: draft?.actionTitle ?? "未设置")
                }
            }
            .formStyle(.grouped)
            .confirmationDialog("替换已有组合？", isPresented: $confirmOverwrite, titleVisibility: .visible) {
                Button("替换", role: .destructive) {
                    if let pendingChord { commit(pendingChord) }
                }
            } message: {
                if let conflictingChord {
                    Text("\(conflictingChord.title) 已映射为 \(conflictingChord.actionTitle)。保存后会替换它。")
                }
            }
            .frame(width: 480, height: 500)
            .navigationTitle(draft == nil ? "添加组合键" : "编辑组合键")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: dismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .keyboardShortcut(.defaultAction)
                        .disabled(shortcut == nil && draft == nil)
                        .accessibilityIdentifier("save-chord")
                }
            }
        }
        .onAppear(perform: installOutsideClickDismiss)
        .onDisappear(perform: removeOutsideClickDismiss)
        .onExitCommand(perform: dismiss)
    }

    private func save() {
        let chord: KPBChord
        if let draft, draft.shortcut == nil, draft.action.keyboardShortcut == shortcut {
            chord = KPBChord(modifier: modifier, key: key, action: draft.action)
        } else if let shortcut {
            chord = KPBChord(modifier: modifier, key: key, shortcut: shortcut)
        } else {
            return
        }
        if let conflict = existingChords.first(where: { $0.id == chord.id && $0.id != draft?.id }) {
            pendingChord = chord
            conflictingChord = conflict
            confirmOverwrite = true
            return
        }
        commit(chord)
    }

    private func commit(_ chord: KPBChord) {
        onSave(chord, draft?.id)
        dismiss()
    }

    private func installOutsideClickDismiss() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            if let sheet = NSApp.windows.first(where: { $0.isVisible && $0.sheetParent != nil }),
               event.window == sheet.sheetParent {
                dismiss()
                return nil
            }
            return event
        }
    }

    private func removeOutsideClickDismiss() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }
}

struct SingleKeyShortcutEditor: View {
    let key: KPBKey
    let dismiss: () -> Void
    let onSave: (KeyboardShortcut) -> Void
    @State private var shortcut: KeyboardShortcut?

    init(key: KPBKey, shortcut: KeyboardShortcut?, dismiss: @escaping () -> Void, onSave: @escaping (KeyboardShortcut) -> Void) {
        self.key = key
        self.dismiss = dismiss
        self.onSave = onSave
        _shortcut = State(initialValue: shortcut)
    }

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent("掌机按键", value: key.title)
                Section("Mac 快捷键") {
                    KeyboardShortcutFields(shortcut: $shortcut)
                }
            }
            .formStyle(.grouped)
            .frame(width: 480, height: 410)
            .navigationTitle("自定义单键动作")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: dismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let shortcut else { return }
                        onSave(shortcut)
                        dismiss()
                    }
                    .disabled(shortcut == nil)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("save-key-shortcut")
                }
            }
        }
        .onExitCommand(perform: dismiss)
    }
}

private struct KeyboardShortcutFields: View {
    @Binding var shortcut: KeyboardShortcut?
    var defaultTitle = "未设置"
    @State private var showsManualPicker = false
    @State private var monitor: Any?
    @State private var recordingWindow: NSWindow?
    @State private var capturedKey: UInt16?

    var body: some View {
        LabeledContent("发送", value: shortcut?.title ?? defaultTitle)
            .accessibilityIdentifier("shortcut-value")
        Button(monitor == nil ? "录入快捷键" : "停止录入") {
            if monitor == nil { startRecording() } else { stopRecording() }
        }
        .accessibilityIdentifier("record-shortcut")
        if monitor != nil {
            Text("按下要发送的键或组合，再松开。")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        DisclosureGroup("手动选择", isExpanded: $showsManualPicker) {
            Picker("键", selection: keyCode) {
                Text("选择按键").tag(nil as Int?)
                ForEach(KeyboardShortcut.keys) { key in Text(key.title).tag(Optional(key.code)) }
                if let code = shortcut?.keyCode, !KeyboardShortcut.keys.contains(where: { $0.code == code }) {
                    Text("键码 \(code)").tag(Optional(code))
                }
            }
            Group {
                Toggle("Command ⌘", isOn: manualShortcut.command)
                Toggle("Shift ⇧", isOn: manualShortcut.shift)
                Toggle("Option ⌥", isOn: manualShortcut.option)
                Toggle("Control ⌃", isOn: manualShortcut.control)
            }
            .disabled(shortcut == nil)
        }
        .disabled(monitor != nil)
        .onDisappear(perform: stopRecording)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { notification in
            if (notification.object as? NSWindow) === recordingWindow { stopRecording() }
        }
    }

    private var keyCode: Binding<Int?> {
        Binding(get: { shortcut?.keyCode }, set: { code in
            guard let code else { shortcut = nil; return }
            var value = shortcut ?? KeyboardShortcut(keyCode: code)
            value.keyCode = code
            shortcut = value
        })
    }

    private var manualShortcut: Binding<KeyboardShortcut> {
        Binding(get: { shortcut ?? .returnKey }, set: { shortcut = $0 })
    }

    private func startRecording() {
        guard let window = NSApp.keyWindow else { return }
        recordingWindow = window
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak window] event in
            guard let window, window.isKeyWindow, event.window == nil || event.window === window else { return event }
            if event.type == .keyUp {
                guard event.keyCode == capturedKey else { return event }
                stopRecording()
                return nil
            }
            guard !event.isARepeat, capturedKey == nil else { return nil }
            let flags = event.modifierFlags
            shortcut = KeyboardShortcut(keyCode: Int(event.keyCode), command: flags.contains(.command),
                                        shift: flags.contains(.shift), option: flags.contains(.option), control: flags.contains(.control))
            capturedKey = event.keyCode
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recordingWindow = nil
        capturedKey = nil
    }
}
