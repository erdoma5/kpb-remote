import SwiftUI

@main
struct KPBRemoteApp: App {
    @StateObject private var model = RemoteModel()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("KPB Remote", id: "remote") {
            RemoteWindow(model: model)
                .frame(minWidth: 860, minHeight: 590)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1020, height: 650)
        .windowResizability(.contentMinSize)

        MenuBarExtra("KPB Remote", systemImage: model.recording ? "mic.fill" : "gamecontroller") {
            Text(model.message)
            Button("打开 KPB Remote") {
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "remote")
            }
            Divider()
            Button("退出 KPB Remote") { NSApplication.shared.terminate(nil) }
        }
    }
}

private enum RemotePage: String, CaseIterable, Identifiable {
    case keys, desktop, voice, connection

    var id: Self { self }

    var title: String {
        switch self {
        case .keys: "按键映射"
        case .desktop: "远程桌面"
        case .voice: "语音输入"
        case .connection: "掌机连接"
        }
    }

    var detail: String {
        switch self {
        case .keys: "点选掌机上的按键，查看或编辑动作。"
        case .desktop: "选择在掌机上显示的 Mac 画面。"
        case .voice: "设置语音工具和接收掌机声音的设备。"
        case .connection: "通过同一 Wi-Fi 连接 KPB 和这台 Mac。"
        }
    }

    var symbol: String {
        switch self {
        case .keys: "gamecontroller"
        case .desktop: "display"
        case .voice: "waveform"
        case .connection: "link"
        }
    }
}

private struct RemoteWindow: View {
    @ObservedObject var model: RemoteModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = RemotePage.keys
    @State private var hoveredPage: RemotePage?
    @State private var showsPairing = false

    private var connectionTitle: String {
        if model.connected { return "KPB 已连接" }
        return model.listening ? "等待 KPB 连接" : "连接服务未就绪"
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(RemoteAppearance.border).frame(width: 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                pageHeader
                ZStack(alignment: .topLeading) {
                    KeySettingsView(model: model, isVisible: page == .keys)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 16)
                        .opacity(page == .keys ? 1 : 0)
                        .allowsHitTesting(page == .keys)
                        .accessibilityHidden(page != .keys)
                    if page != .keys {
                        ScrollView {
                            settings
                                .frame(maxWidth: 675, alignment: .leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 24)
                                .padding(.bottom, 18)
                        }
                    }
                }
                statusBar
            }
            .background(RemoteAppearance.canvas)
        }
        .foregroundStyle(RemoteAppearance.ink)
        .tint(RemoteAppearance.accent)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: page)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && !model.recording && !model.testingAudio { model.refreshDevices() }
        }
        .sheet(isPresented: $showsPairing) {
            QuickPairingSheet(approve: model.approvePairing, dismiss: { showsPairing = false })
                .tint(RemoteAppearance.accent)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 37, height: 37)
                    .accessibilityHidden(true)
                Text("KPB Remote")
                    .font(.system(size: 15, weight: .semibold))
            }
            .padding(.leading, 4)
            .padding(.bottom, 25)

            VStack(spacing: 5) {
                ForEach(RemotePage.allCases) { item in
                    Button {
                        page = item
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 15, weight: .medium))
                                .frame(width: 20)
                                .accessibilityHidden(true)
                            Text(item.title).font(.system(size: 13, weight: page == item ? .semibold : .medium))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 11)
                        .frame(height: 38)
                        .contentShape(Rectangle())
                        .background(navBackground(for: item), in: RoundedRectangle(cornerRadius: 9))
                        .foregroundStyle(page == item ? RemoteAppearance.accent : RemoteAppearance.muted)
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveredPage = $0 ? item : nil }
                    .accessibilityAddTraits(page == item ? .isSelected : [])
                    .accessibilityIdentifier("page-\(item.rawValue)")
                }
            }

            Spacer(minLength: 20)
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(model.connected ? RemoteAppearance.accent : RemoteAppearance.muted)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(connectionTitle).font(.caption.weight(.medium))
                }
                if !model.connected && page != .connection {
                    Button {
                        showsPairing = true
                    } label: {
                        Label("配对掌机", systemImage: "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .disabled(!model.listening)
                    .accessibilityIdentifier("sidebar-pairing")
                }
            }
            .foregroundStyle(RemoteAppearance.muted)
            .padding(.horizontal, 5)
        }
        .padding(.top, 35)
        .padding(.bottom, 19)
        .padding(.horizontal, 14)
        .frame(width: 177)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(RemoteAppearance.sidebar)
    }

    private var pageHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(page.title)
                    .font(.system(size: 29, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(page.detail)
                    .font(.callout)
                    .foregroundStyle(RemoteAppearance.muted)
            }
            Spacer(minLength: 12)
            if page == .keys || page == .voice {
                RemotePill(title: "语音键 \(model.voiceKey.title)", symbol: "mic")
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 29)
        .padding(.bottom, 17)
    }

    private func navBackground(for item: RemotePage) -> Color {
        if page == item { return RemoteAppearance.selected }
        return hoveredPage == item ? RemoteAppearance.border.opacity(0.57) : .clear
    }

    @ViewBuilder private var settings: some View {
        switch page {
        case .keys: EmptyView()
        case .desktop: ScreenSettingsView(screen: model.screen)
        case .voice: VoiceSettingsView(model: model)
        case .connection: ConnectionSettingsView(model: model, showsPairing: $showsPairing)
        }
    }

    private var statusBar: some View {
        let hasUpdate = model.recording || model.message != connectionTitle
        return HStack(spacing: 8) {
            if model.recording {
                Label("录音中", systemImage: "mic.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RemoteAppearance.accent)
            }
            Text(model.message)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(model.message)
            Spacer(minLength: 0)
        }
        .foregroundStyle(RemoteAppearance.muted)
        .padding(.horizontal, 24)
        .frame(height: 32)
        .overlay(alignment: .top) { Rectangle().fill(RemoteAppearance.border).frame(height: 1) }
        .opacity(hasUpdate ? 1 : 0)
        .accessibilityHidden(!hasUpdate)
    }
}
