# KPB Remote

用 KONKR Pocket BLOCK 的麦克风和实体按键控制 Mac。默认按住 **R1** 说话，松开后将音频尾部送完，再释放 Mac 的 Fn。微信输入法负责在当前输入框里出字，用户确认后自行提交。

可按[构建说明](#构建)从源码生成 Mac App 和 KPB 安装包，再按下方步骤配对。开发构建可以直接使用 `dist/KPB Remote.app` 和 `dist/KPB-Remote-arm64-debug.apk`。

## 首次使用

1. 打开 Mac 的 `.dmg`，把 KPB Remote 拖到「应用程序」，再从「应用程序」打开。点击「授权辅助功能」，在 **系统设置 → 隐私与安全性 → 辅助功能** 中允许 KPB Remote。macOS 若询问局域网权限，也选择允许。
2. Mac App 优先使用已启用的 `BlackHole 2ch`。缺少设备时，点「设置 BlackHole 2ch」并完成 macOS 的管理员确认。App 会按需下载并验校官方安装包，安装后只重新加载系统音频服务。这一步可能暂时中断通话和录音。手边没有 KPB 时，可以在 macOS 的 **声音 → 输入** 里查看 `BlackHole 2ch` 的输入电平，再在 KPB Remote 点「发送测试音」，确认电平跳动。
3. 在 KPB Remote 的「语音工具」选择「微信输入法」。连接 KPB 后，按住语音键会按需临时切换输入法和 macOS 默认麦克风，结束后恢复；已经使用微信输入法和所选回环设备时不会重复切换，也不等待路由准备。如果微信输入法此前指定过固定麦克风，请将它改为「自动检测」。触发方式使用**长按 Fn**，在 Codex 中使用语音输入文字的模式。
4. 在 KONKR Pocket BLOCK 上打开 `KPB-Remote-1.0.0-KPB-arm64.apk`。如果系统提示，允许当前文件管理器或浏览器「安装未知应用」，再点「安装」。若已安装调试版，请先卸载调试版，安装后重新配对。将两台设备连到同一 Wi‑Fi。Mac 点「配对掌机」，KPB 点「配对附近的 Mac」，照着 Mac 上的提示依次按下实体 A、B、X、Y。输入正确后自动配对并记住所选 Mac。需要语音时授权麦克风。
5. 在 Mac 点进要使用的输入框，例如 Codex、Kimi Code 或 DeepSeek Harness 的草稿框。保持 **KPB Remote** 在掌机前台，按住 R1 说话，松开后确认文字进入草稿。

掌机固定正向横屏。连接页、设备选择和会话菜单可用方向键或左摇杆选择、A 确认、B 返回。配对时直接用实体 A／B／X／Y 输入，错误后自动重试，页面只保留取消入口，不显示虚拟按键或确认按钮。

## 按键配置

### 默认键位

| 按键 | 动作 |
| --- | --- |
| ↑ ↓ ← → | 移动 Mac 指针，轻按移动 1 个 Mac 显示点，长按迅速加速，支持斜向。放大后起步更柔和，持按保持快速 |
| A | 轻点鼠标左键。按住 A 加方向键从首次移动开始拖选，松开 A 释放左键 |
| B | 每按一次发送一次 Esc。需要两次 Esc 时，点按两次 B |
| X / Y | X 轻点撤销。Y 轻点退格，按住后按 macOS 键盘重复参数连续删除 |
| R1 | 长按录入，松开后转写留在草稿。短按发送回车，可在 Mac 的「语音输入」关闭 |
| L1 | 发一次系统 Tab |
| L2 / R2 | 播放整屏时点按切换上一块 / 下一块显示器，窗口总览中也可用 |
| Select | A 回车，B 全选 ⌘A，X 重做，Y 向前删除，↑／↓ 翻页，←／→ Home／End，Start 开关窗口总览 |
| Start | 单按无动作。按住 Start 加方向键发送系统原生 ↑ ↓ ← →，持续按住时按 macOS 键盘重复参数连续发送 |
| 自定义 1 / 2 | 自定义 1 打开掌机会话菜单，自定义 2 显示键位提示 |
| AYA、音量 ±、电源 | 由掌机处理 |
| `=` | 中央等号键，可配置单键动作或设为语音键，默认未分配 |

`Select + A` 在 A 松开且窗口与焦点保持一致时发送一次普通回车。录音结束后，转写保留在草稿中。

### 编辑映射

- Mac 的「按键映射」默认显示原子白 3D 模型。通过模型上方的配色菜单选原子白、元祖灰或方块紫，Mac 会记住选择。拖动旋转、滚动缩放，也可用「正面」「背面」「左侧」「右侧」「顶部」「底部」定位。点击模型上的键会高亮，并在右侧显示对应动作。「列表」以原生 macOS 列表展示同一套逻辑键位，便于快速查找和辅助功能操作。
- 播放时，右上角会短暂显示动作名和对应键位，例如「回车 · SELECT + A」。移动指针、拖选和连续删除在操作期间持续显示。
- 「演示 R1」会转到背面，播放 R1 的按下和松开，便于在 KPB 离线时检查动效。
- KPB 已连接时，在「3D 模型」页按掌机实体键可预览键帽下压和回弹。L2／R2 切屏时也会显示。切换到列表或其他设置页时结束预览。
- 在「单键动作」可直接选回车、Tab、Esc、退格、复制、粘贴、撤销或重做。要设置其他快捷键，选「自定义快捷键…」。单键和组合键编辑器均可点「录入快捷键」，按下并松开要发送的 Mac 键或组合，再点保存。也可展开「手动选择」设置按键和修饰键。
- 单键动作菜单第一项是「未分配」。组合键列表提供逐项开关，以及底部 `＋` 添加、`−` 移除和「编辑…」。关闭开关只暂停使用，移除才会从列表隐藏。KPB 侧以 Select／Start 为修饰键，动作键支持 A／B／X／Y／方向键、Start 和 L1／R1／L2／R2，Mac 侧支持 Command／Shift／Option／Control 与常用键码，例如 `Select + B → ⌘A`。配置保存在 Mac，移除后的组合可重新添加。恢复推荐键位会清除自定义组合并重新显示、启用全部默认组合。
- 要更换语音键，点选目标键，再选择「按住说话」。「短按语音键发送」默认开启，随当前语音键生效，可在 Mac 的「语音输入」关闭。回车发给短按时可确认的输入框。收尾期间短按会等待输入框写入转写并恢复音频路由。如果界面提示暂未确认转写，看到草稿后再短按一次。新版键位立即同步给已连接的 KPB。将语音键改绑后，R1 也可设为鼠标右键。复制和粘贴可按需分配给其他键。鼠标和键盘操作需要 Mac 辅助功能权限。
- 等号作为语音键时，在映射页点「查看等号键设置」，可通过当前 Wi-Fi 打开掌机设置。然后在「掌机设置 → 手柄 → 自定义按键」选择等号，按键方式选「短按」，功能选「输入键盘指定按键 → KEYCODE_EQUALS」，白名单勾选 KPB Remote，最后点「保存」。掌机系统的按键配置可能不会立即生效，保存后重启掌机一次，确保自定义键码被正确加载。再回到 KPB Remote，按住等号约 2 秒验证绿色麦克风，松开结束。如果触发 Home 或无反应，检查是否误选「回到主屏幕」或「长按」。

## 远程桌面

1. 在 Mac 的「远程桌面」页打开「允许已配对的 KPB 查看桌面」。这个开关会在下次启动时恢复。首次开启时允许 macOS 的屏幕录制权限，若系统要求则退出并重新打开 KPB Remote。
2. 默认共享整块主显示器。多屏时，在「共享显示器」中选一块。整屏桌面和调度中心都可以用 L2／R2 切屏。要固定共享一个窗口，展开「高级选项 → 指定窗口」。选不到新开的窗口时点「刷新窗口列表」。
3. 首次配对成功后直接进入桌面。此后打开 KPB Remote 会自动连接并播放。上黑边显示当前显示器及录音、转写或重连状态，下黑边在首次播放和切屏后短暂提示 L2／R2 和窗口总览。指定窗口仍固定在共享窗口。自定义 1 或 Android 返回打开会话菜单，可继续观看、配对另一台 Mac 或退出。按住 R1 或已配置的语音键说话，松开后转写到 Mac 当前的输入框。再次短按同一个键发送一次回车。
4. 在 KPB 上轻点 Mac 画面，触点会短暂显示圆圈，Mac 在对应位置执行一次鼠标左键单击。双指张开可放大到 4 倍，放大后单指拖动只平移显示区域，双指捏合到最小回到整幅画面。缩放或平移时会暂时隐藏掌机指针。方向键轻按微调，长按加速，放大时自动降低移动速度。

显示首帧后即可用实体键控制，退出时会释放按键并结束录音。播放时掉线会用已保存的配对信息尝试重连。恢复后请先松开按键和扳机，并让摇杆回中，再重新操作。共享指定窗口时，只有它处于 Mac 前台才允许控制。看到暂停提示时，请在 Mac 切回共享窗口或改选整屏。

画面通过局域网的 WebRTC 连接发到 KPB，配对信令和语音继续走原来的加密控制连接。支持的 Android 解码器使用 1440×1080、20 fps 的 H.264 串流，码率根据连接调整。兼容档使用 960×720。高画质在首帧前遇到可恢复的视频连接故障时，会自动尝试兼容档一次。画面按比例适配屏幕。退出观看、KPB 断开或关闭共享时结束串流。

## 视觉系统

Mac 界面不维护独立品牌主题色，优先融入 macOS。导航、分段控件、表单和按钮使用原生组件，强调色、文字、背景和状态色均跟随系统设置。

| 用途 | 实现方式 |
| --- | --- |
| 选中、焦点和关键操作 | `Color.accentColor`，跟随用户的系统强调色 |
| 正文与辅助文字 | `.primary` / `.secondary` |
| 窗口、表单和控件背景 | `windowBackgroundColor`、`controlBackgroundColor` 与系统材质 |
| 成功、警告和错误 | 系统语义色，配合图标和文字 |
| 3D 模型选中态 | 从 `NSColor.controlAccentColor` 读取当前系统强调色 |
| 桌面图标 | 元祖灰背景使用 `#C7C3BA → #8B837D` 暖灰渐变，搭配深墨屏幕与静态默认 macOS 蓝 `#0A84FF` |

Android 使用对应的中性深灰和蓝色焦点，不保留之前的青色、黄色或复古红界面色板。菜单栏图标遵循 macOS 单色模板规范：掌机轮廓表示等待连接，附加圆点表示已连接，麦克风表示录音中。系统颜色入口为 `mac/Sources/KPBRemote/RemoteTheme.swift`。Mac 应用图标与 Android 自适应图标共用 `scripts/render-mac-icon.swift` 的绘制数据。修改图案后，可用 `swift scripts/render-mac-icon.swift --android android/app/src/main/res/drawable-xxxhdpi` 更新 Android 图标。

## 自动化测试

```sh
./scripts/test-mac.sh
./scripts/test-android.sh
```

Mac 使用 XCTest，覆盖键位迁移、指针加速、协议编码和完整语音会话状态。Android 使用 JUnit 4，覆盖实体键与轴输入状态、R1 按下立即采集与松开、重连策略、视频降级、配对码和视野变换。测试不依赖 Mac 权限、KPB 或局域网；串流硬解、真实键码和音频路由仍按下方流程在设备上验收。

在 Mac 上运行 `./scripts/smoke-key-preview.sh` 可通过加密回环连接检查 L2／R2 的输入、3D 动画和复位。脚本使用 JDK 17 和 Mac WebKit，以模拟事件覆盖切屏、离开 3D 页、重新订阅和断线。

## 构建

Mac 端需要 macOS 14 与 Xcode 或 Swift 命令行工具。Android 需要 JDK 17、Gradle 8.6、Android SDK Platform 34 和 Build Tools 34.0.0。Android Studio 也可以直接打开 `android/`。

```sh
./scripts/build-mac.sh
./scripts/build-android.sh
./scripts/build-android.sh --kpb
```

`--kpb` 输出 `dist/KPB-Remote-arm64-debug.apk`，只打包 KPB 所需的 arm64 WebRTC 库。默认构建输出 `dist/KPB-Remote-debug.apk`，包含所有原有架构。

Android 脚本默认查找 `~/Library/Android/sdk`，也支持 `ANDROID_HOME`。Mac 脚本默认使用钥匙串中的第一个有效签名身份，以便同一 Bundle ID 在重新构建后继续复用辅助功能和屏幕录制授权；正式发布时启用 Hardened Runtime。可通过 `KPB_SIGN_IDENTITY` 指定固定的签名身份；不要每次改用临时签名。首次从旧临时签名迁移时需要重新授权一次，之后无需删除权限条目。

3D 源文件在 `assets/kpb/KPB_Pocket_Block.blend`，三款配色保存在 Blender 的 glTF Material Variants 中。编辑后可重新导出 Mac 打包使用的同名 GLB。

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b assets/kpb/KPB_Pocket_Block.blend \
  --python-exit-code 1 --python scripts/export-kpb-model.py
```

Mac 正式发布使用 Apple 的 **Developer ID Application** 签名，并通过 `notarytool` 公证。先用 `xcrun notarytool store-credentials` 创建钥匙串配置，再运行以下命令：

```sh
KPB_SIGN_IDENTITY='Developer ID Application: 你的团队名称' \
KPB_NOTARY_PROFILE='你的钥匙串配置名' \
./scripts/release-mac.sh --dmg
```

公证票据附加到磁盘映像并通过验证后，脚本输出 `dist/KPB-Remote-<版本>-macOS.dmg`，其中的 App 支持 Apple Silicon 和 Intel Mac。省略 `--dmg` 可生成公证过的 `dist/KPBRemote-notarized.zip`。用 `--local-dmg` 可生成文件名带 `-unnotarized` 的本地测试镜像。

KPB 正式 APK 用 `./scripts/release-android.sh` 生成，输出 `dist/KPB-Remote-<版本>-KPB-arm64.apk`。脚本默认读取 `~/.android/kpb-remote-release.p12` 中别名为 `kpb-remote` 的签名密钥，以及 macOS 登录钥匙串里的 `KPB Remote Android release signing` 密码条目。也可以通过 `KPB_ANDROID_KEYSTORE`、`KPB_ANDROID_KEY_ALIAS` 和 `KPB_ANDROID_KEYSTORE_PASSWORD` 注入签名配置。后续版本继续用同一个签名密钥，并递增 `versionCode`。请单独备份签名密钥和密码。

Mac 只使用辅助功能、屏幕录制和本地网络权限，均在对应功能入口说明用途。Android 只声明网络、网络状态和 KPB 麦克风权限，麦克风仅在开始语音输入时请求；不需要摄像头、通讯录、位置或存储权限。

本地安装 Mac 版时，脚本先构建和验证签名，再替换 `/Applications/KPB Remote.app` 并启动，最后打印版本、构建号和可执行文件的 SHA-256。可用 `KPB_MAC_INSTALL_PATH` 指定其他绝对安装路径，或用 `--no-open` 只安装。

```sh
./scripts/install-mac.sh
adb install -r dist/KPB-Remote-debug.apk
```

## 排查

- **找不到 Mac**：确认两端在同一 Wi‑Fi，Mac 上已经打开 KPB Remote 并允许局域网访问。如果该网络隔离了设备发现，可以展开两端的「手动连接」，输入 Mac 地址和 32 位配对码。Mac 端口为 `38387/TCP`，快速配对使用 `38388/TCP`。
- **一直等不到画面**：确认 Mac 已解锁，允许 KPB Remote 录制屏幕并开启共享，两台设备在能互相访问的同一 Wi‑Fi 内。
- **屏幕长按能用，实体键无反应**：先检查 Mac 映射和掌机系统的按键设置。测试 `R1` 时确认没有被掌机系统工具或其他前台界面接管。
- **微信输入法有弹窗、没有出字**：在 macOS 的声音输入面板用测试音检查电平。在微信输入法的「语音输入 → 麦克风」检查「自动检测」。如果它仍选用内置麦克风，可以显式选 `BlackHole 2ch` 排查。再确认微信输入法有麦克风权限，并用实体键盘长按 Fn 验证语音快捷键。
- **松开 R1 后弹出 macOS 听写**：macOS 的听写快捷键会与微信输入法的 Fn 长按冲突。在「系统设置 → 键盘 → 听写」中关闭听写快捷键或改用其他快捷键；语音设置页会检测并提示这项冲突。
- **弹出微信输入法的 AI 录音笔**：微信输入法的「按住说话」和「开始录音」各有独立快捷键。如果「开始录音」是 `Fn + A`，KPB 送音和收尾期间按到 Mac 键盘的 A 就可能启动录音笔。可在「微信输入法设置 → 快捷键 → AI 录音笔」取消勾选「开始录音」，同时保留语音输入的「按住说话」。

KPB 与 Mac 之间通过带配对认证的局域网加密连接传送按键和内存中的 PCM 音频。微信输入法的语音识别和数据处理由输入法自身提供。

## 许可证

KPB Remote 的原创代码和资源采用 [MIT License](LICENSE)。项目内置的 three.js 保留其 [MIT 许可证和版权声明](mac/Resources/KeyModel/Three-LICENSE.txt)，其他第三方依赖遵循各自的许可证。KPB Remote 是独立项目，KONKR Pocket BLOCK 和微信输入法各自遵循其厂商的条款。
