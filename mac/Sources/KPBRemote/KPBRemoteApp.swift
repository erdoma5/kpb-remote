import SwiftUI

@main
struct KPBRemoteApp: App {
    @StateObject private var model = RemoteModel()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("KPB Remote", id: "remote") {
            RemoteWindow(model: model)
                .frame(minWidth: 900, minHeight: 640)
                .tint(RemoteTheme.accent)
        }
        .defaultSize(width: 1100, height: 720)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            Text(model.message)
            Button("打开 KPB Remote") {
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "remote")
            }
            Divider()
            Button("退出 KPB Remote") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(nsImage: RemoteMenuBarIcon.image(connected: model.connected, recording: model.recording))
                .accessibilityLabel(model.recording ? "KPB Remote，录音中" : model.connected ? "KPB Remote，已连接" : "KPB Remote，等待连接")
        }
    }
}

private enum RemotePage: String, CaseIterable, Identifiable {
    case keys, desktop, voice, connection, permissions

    var id: Self { self }

    var title: String {
        switch self {
        case .keys: "按键映射"
        case .desktop: "远程桌面"
        case .voice: "语音输入"
        case .connection: "掌机连接"
        case .permissions: "系统权限"
        }
    }

    var symbol: String {
        switch self {
        case .keys: "gamecontroller"
        case .desktop: "display"
        case .voice: "waveform"
        case .connection: "link"
        case .permissions: "lock.shield"
        }
    }
}

private struct SidebarNavigationLabel: View {
    let item: RemotePage
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isSelected ? RemoteTheme.onAccent : RemoteTheme.accentText)
                .frame(width: 28, height: 28)
                .background(isSelected ? RemoteTheme.signal : RemoteTheme.accentSurface,
                            in: RoundedRectangle(cornerRadius: 7))
                .accessibilityHidden(true)
            Text(item.title)
                .font(.callout.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? RemoteTheme.accentText : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(isSelected ? RemoteTheme.accentSurface : isHovered ? RemoteTheme.secondarySurface : .clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

private struct RemoteWindow: View {
    @ObservedObject var model: RemoteModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var page: RemotePage? = .keys
    @State private var showsPairing = false

    private var currentPage: RemotePage { page ?? .keys }
    private var connectionTitle: String {
        if model.connected { return "KPB 已连接" }
        return model.listening ? "等待 KPB 连接" : "连接服务未就绪"
    }

    var body: some View {
        HStack(spacing: 0) {
            List {
                ForEach(RemotePage.allCases) { item in
                    Button {
                        page = item
                    } label: {
                        SidebarNavigationLabel(item: item, isSelected: currentPage == item)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(currentPage == item ? .isSelected : [])
                    .accessibilityIdentifier("page-\(item.rawValue)")
                    .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .frame(maxHeight: .infinity)
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: 10) {
                    Image(nsImage: RemoteTheme.applicationIcon)
                        .resizable()
                        .frame(width: 38, height: 38)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("KPB Remote")
                            .font(.headline)
                        Text("掌机与 Mac，自然连接")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 9) {
                        Circle()
                            .fill(model.connected ? Color.green : Color.secondary.opacity(0.55))
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Text(connectionTitle)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(model.connected ? .primary : .secondary)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    if !model.connected {
                        Button {
                            showsPairing = true
                        } label: {
                            Label("配对掌机", systemImage: "plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(!model.listening)
                        .accessibilityIdentifier("sidebar-pairing")
                    }
                }
                .padding(14)
                .overlay(alignment: .top) { Divider() }
            }
            .frame(width: 208)
            .background(Color(nsColor: .controlBackgroundColor))
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
                .navigationTitle(currentPage.title)
                .toolbar {
                    if currentPage == .keys || currentPage == .voice {
                        ToolbarItem {
                            Label("语音键 \(model.voiceKey.title)", systemImage: "mic")
                                .font(.callout)
                                .foregroundStyle(RemoteTheme.accentText)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(RemoteTheme.accentSurface, in: Capsule())
                        }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { statusBar }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.refreshPermissions()
                if !model.recording && !model.testingAudio { model.refreshDevices() }
            }
        }
        .sheet(isPresented: $showsPairing) {
            QuickPairingSheet(approve: model.approvePairing, dismiss: { showsPairing = false })
        }
    }

    @ViewBuilder private var detail: some View {
        switch currentPage {
        case .keys: KeySettingsView(model: model, isVisible: true)
        case .desktop: ScreenSettingsView(screen: model.screen)
        case .voice: VoiceSettingsView(model: model)
        case .connection: ConnectionSettingsView(model: model, showsPairing: $showsPairing)
        case .permissions: PermissionSettingsView(model: model)
        }
    }

    @ViewBuilder private var statusBar: some View {
        if model.recording || model.message != connectionTitle {
            HStack(spacing: 8) {
                if model.recording {
                    Label("录音中", systemImage: "mic.fill")
                        .foregroundStyle(.green)
                }
                Text(model.message)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(model.message)
                Spacer(minLength: 0)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .frame(height: 30)
            .background(.bar)
        }
    }
}
