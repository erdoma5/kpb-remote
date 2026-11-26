import SwiftUI

struct EqualKeyGuideView: View {
    let dismiss: () -> Void
    let openSettings: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    GuideSection(title: "1. 在 Mac 上", items: [
                        "在按键映射中选择中央等号键，再选择「按住说话」。"
                    ])
                    Button("打开掌机设置", action: openSettings)
                        .buttonStyle(.borderedProminent)
                    Text("通过当前 Wi-Fi 打开设置首页。Mac 不会修改系统配置，请按下面步骤确认并保存。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    GuideSection(title: "2. 在掌机设置中", items: [
                        "打开「掌机设置 → 手柄 → 自定义按键」，选择等号。",
                        "按键方式选择「短按」。",
                        "功能选择「输入键盘指定按键」，键码选择「KEYCODE_EQUALS」。",
                        "「应用白名单」勾选 KPB Remote。",
                        "点击编辑页底部的「保存」。"
                    ])
                    GuideSection(title: "3. 保存后重启掌机", items: [
                        "掌机系统的按键配置可能不会立即生效。保存后重启掌机一次，确保自定义键码被正确加载。"
                    ])
                    GuideSection(title: "4. 回到 KPB Remote 验证", items: [
                        "按住等号约 2 秒，确认绿色麦克风出现，松开后结束输入。",
                        "如果触发 Home 或没有反应，检查是否误选「回到主屏幕」或「长按」。"
                    ])
                }
                .padding(24)
            }
            .frame(width: 620, height: 540)
            .navigationTitle("等号键设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", action: dismiss)
                }
            }
        }
    }
}

private struct GuideSection: View {
    let title: String
    let items: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 9) {
                    Text("•")
                        .foregroundStyle(RemoteTheme.accent)
                    Text(item)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
            }
        }
    }
}
