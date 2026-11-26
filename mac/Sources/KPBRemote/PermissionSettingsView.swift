import SwiftUI

struct PermissionSettingsView: View {
    @ObservedObject var model: RemoteModel

    var body: some View {
        Form {
            Section("控制 Mac") {
                LabeledContent("辅助功能") {
                    RemoteStatusValue(
                        title: model.accessibilityGranted ? "已允许" : "需要授权",
                        systemImage: model.accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                        color: model.accessibilityGranted ? .green : .orange
                    )
                }
                Text("用于向前台 Mac 应用发送键盘、鼠标操作和语音快捷键。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if !model.accessibilityGranted {
                    HStack {
                        Button("授权辅助功能…") { model.requestAccessibility() }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("accessibility-permission")
                        Button("打开系统设置") { model.openAccessibilitySettings() }
                    }
                }
            }

            Section("远程桌面") {
                LabeledContent("屏幕录制") {
                    RemoteStatusValue(
                        title: model.screen.captureGranted ? "已允许" : "共享画面时需要",
                        systemImage: model.screen.captureGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                        color: model.screen.captureGranted ? .green : .orange
                    )
                }
                Text("仅用于把所选显示器或窗口发送到已配对的 KPB，不会上传画面。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if !model.screen.captureGranted {
                    HStack {
                        Button("请求屏幕录制权限…") { model.screen.requestPermission() }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("screen-recording-permission")
                        Button("打开系统设置") { model.screen.openPermissionSettings() }
                    }
                }
            }

            Section("掌机连接") {
                LabeledContent("本地网络") {
                    RemoteStatusValue(
                        title: model.listening ? "配对服务已启动" : "等待系统授权或服务恢复",
                        systemImage: model.listening ? "checkmark.circle.fill" : "clock",
                        color: model.listening ? .green : .orange
                    )
                }
                Text("用于发现同一 Wi-Fi 上的 KPB，并传输加密按键、语音和串流信令。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("隐私范围") {
                Label {
                    Text("无需完全磁盘访问、输入监控、摄像头或 Mac 麦克风权限。KPB 麦克风只会在你按住语音键时使用。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "hand.raised")
                        .foregroundStyle(RemoteTheme.accent)
                }
            }
        }
        .remoteSettingsPage()
        .onAppear { model.refreshPermissions() }
    }
}
