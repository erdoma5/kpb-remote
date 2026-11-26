# KPB Remote 项目指引

KPB Remote 将 KONKR Pocket BLOCK（KPB）用作 Mac 远程桌面遥控器。首次配对后自动进入桌面，之后打开掌机 App 自动连接。用户操作方式、[默认键位](README.md#默认键位)、依赖和排障见 [README.md](README.md)。

## 行为约束

- 按键使用系统级键盘、鼠标和应用操作，避免绑定特定 Agent 或应用的专用快捷键。单键和组合均支持录入或手动选择 Mac 快捷键。组合键消耗动作键的普通按下和松开事件。支持按键松开确认的掌机在动作键松开且窗口与焦点保持一致时发送回车，默认映射为 `Select + A`。`Select + Start` 在整屏模式下于 Start 松开时切换调度中心。
- 默认语音键为 R1。按下立即开始采集，开启「短按语音键发送」时先在掌机暂存开头音频，确认长按后送音，短按松开时发送一次回车。开关默认开启并随当前语音键生效。长按松开后送完尾音，再释放 Mac 的 Fn，转写留在草稿。收尾期间的短按仅在观察到输入框新增文字、路由恢复且窗口与焦点仍可确认时发送。转写无法确认时，等看到草稿后再短按。Mac 使用 BlackHole 2ch 和微信输入法，临时音频路由与输入法应在会话结束后恢复。
- A 映射为左键时，未拖动的松开执行单击。按住 A 后首次移动开始拖选，拖选后松开只释放左键。切换来源、KPB 失焦、断线或 Mac 睡眠时释放键盘和鼠标状态并结束录音。重连后摇杆和扳机须先回中或松开。
- 已配对的加密控制连接承载输入、麦克风 PCM 和视频信令。ScreenCaptureKit 采集，WebRTC H.264 传输。首帧和当前画面来源都就绪后才转发画面操作。指定窗口须位于前台。整屏方向键只在当前显示器内移动。
- 首次配对用 Bonjour 发现 Mac，并用 KPB 实体 A／B／X／Y 输入序列。输对自动保存长期凭据，输错可重试，保留手动连接入口。
- 升级仅迁移匹配旧默认的键位，保留自定义动作和 Android 键码映射。关闭组合只暂停使用，移除才隐藏。恢复推荐键位时清除自定义组合，并恢复和启用全部默认组合。

## UI 约束

- Mac 设置使用原生控件和系统强调色，支持深色模式和高对比度。连接状态、当前语音键、共享来源、选中键及其动作应易于辨认。桌面图标沿用元祖灰与静态蓝色，菜单栏使用单色模板图标区分连接和录音状态。
- 3D 映射通过本地 GLB 的 `wire_id` 关联现有逻辑键，区分选中与按下。3D 页可见时订阅掌机实体键状态，键帽动画与桌面输入授权独立。短按也播放一次完整动画，离开页面或断线时复位。保留原生列表和「演示 R1」。
- 掌机固定正向横屏，按 3.33 英寸、4:3、960×720 检查可读性。方向键或左摇杆移动焦点，A 确认，B 返回。连接、播放、录音和失败应有对应反馈。录音用右上角绿色麦克风，动作提示使用 Mac 实际执行的动作和键位。
- 有效单指轻点按当前视野换算为 Mac 左键单击。黑边、拖动、长按、捏合和来源切换应取消点击。双指以手指中心为锚点缩放，放大后单指拖动平移视野。手势期间隐藏掌机指针，画面稳定后恢复。指针靠近边缘时视野限速跟随。重连期间保留最后一帧并暂停输入，仍可缩放和平移。

## 代码入口

| 方向 | 主要位置 |
| --- | --- |
| Mac 界面与操作协调 | `mac/Sources/KPBRemote/KPBRemoteApp.swift`、`RemoteModel.swift` |
| 键位定义、推荐布局与迁移 | `mac/Sources/KPBRemote/RemoteKey.swift`、`KeyLayoutStore.swift` |
| 前台输入框聚焦与回车 | `mac/Sources/KPBRemote/DesktopInput.swift` |
| Mac 串流采集与发送 | `mac/Sources/KPBRemote/ScreenBroadcast.swift` |
| Mac 语音会话与音频路由 | `mac/Sources/KPBRemote/VoiceSessionController.swift`、`VoiceRouting.swift`、`AudioBridge.swift` |
| 配对和消息 | `mac/Sources/KPBRemote/RemoteServer.swift`、`android/app/src/main/java/app/kpb/remote/BridgeClient.java` |
| KPB 输入状态与配对界面 | `android/app/src/main/java/app/kpb/remote/RemoteInputController.java`、`QuickPairingController.java` |
| KPB 播放协调、解码与麦克风 | `android/app/src/main/java/app/kpb/remote/MainActivity.java`、`ScreenReceiver.java`、`MicrophoneCapture.java` |

## 验证

- 从仓库根目录运行 `./scripts/test-mac.sh` 和 `./scripts/test-android.sh`。新增状态分支时补回归测试，测试入口与测试代码一并纳入版本控制。
- 语音自测使用测试注入的 Fn 事件和模拟音频路由。验证真实转写时使用独立草稿，在录音前完成输入框准备，等 Fn 释放后再发送键盘事件。微信输入法的 AI 录音笔另有快捷键，测试语音输入时避免触发它。
- 修改按键或串流时，在播放页验证 R1 按下、送音、松开、转写和音频路由恢复。检查整屏与指定窗口切换，以及按住摇杆或扳机时断线重连的行为。
- 修改 3D 预览、按键协议或串流时运行 `./scripts/smoke-key-preview.sh`。它使用真实控制协议、Android 输入状态和 Mac WebKit，通过模拟采集来源检查 L2／R2 动画和复位。
- UI 改动通过实际入口检查。Mac 检查小窗口和深浅色，掌机检查 960×720 下的触控区域和实体键焦点。
- 用 `./scripts/build-mac.sh` 和 `./scripts/build-android.sh` 打包受影响的端。验证记录注明模拟接收端或 KPB 真机。实体键、视频硬解、无线网络和长时间运行需真机验证。
