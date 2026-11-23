package app.kpb.remote;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.text.InputType;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.InputDevice;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.IntConsumer;

public final class MainActivity extends Activity implements BridgeClient.Listener {
    // Wire IDs, in the same order as KPBKey on macOS. Power is handled by Android.
    private static final String[] KEY_NAMES = { "", "↑", "↓", "←", "→", "A", "B", "X", "Y", "L1", "R1",
            "L2", "R2", "START", "SELECT", "AYA", "自定义 1", "自定义 2", "=", "音量−", "音量＋" };
    private static final int DEFAULT_VOICE_KEY = 10;
    private static final int START_KEY = 13;
    private static final int SELECT_KEY = 14;
    private static final long R1_HOLD_MILLIS = 200;
    private static final int AUDIO_PERMISSION = 51;
    private final Map<String, Integer> pressed = new HashMap<>();
    private final Set<Integer> heldKeys = new HashSet<>();
    private final Set<String> axesAwaitingRelease = new HashSet<>();
    private final Handler inputHandler = new Handler(Looper.getMainLooper());
    private final Runnable refreshHeldKeys = this::sendHeldKeys;
    private final Runnable reconnect = this::connectRemembered;
    private final Runnable beginR1Hold = this::recognizeR1Hold;
    private final PadNavigation homeNavigation = new PadNavigation(this::moveHomeFocus, this::homeFaceAction);
    private SharedPreferences preferences;
    private FrameLayout viewport;
    private ScrollView form;
    private LinearLayout root;
    private EditText host;
    private EditText code;
    private Button connect;
    private Button quickPair;
    private Button manualOptions;
    private LinearLayout manualFields;
    private Button watch;
    private LinearLayout connectionCard;
    private TextView homeTitle;
    private TextView connectionStatus;
    private TextView eventStatus;
    private BridgeClient bridge;
    private FrameLayout videoPane;
    private ScreenViewport streamViewport;
    private ScreenViewport reconnectFrame;
    private TextView streamLoading;
    private ScreenReceiver screenReceiver;
    private int previousUiVisibility;
    private MicrophoneCapture capture;
    private boolean r1Pending;
    private long r1DownAt;
    private boolean waitingForMac;
    private int capturingKey;
    private int voiceKey = DEFAULT_VOICE_KEY;
    private String startMenuPress;
    private boolean startOpensMenu;
    private PadDialog devicePanel;
    private PadDialog pairingDialog;
    private MacDiscovery discovery;
    private String reconnectAddress, reconnectMacID;
    private byte[] reconnectCredential;
    private int reconnectAttempts;
    private boolean autoConnectAttempted;
    private boolean wantsDesktop;
    private boolean resumed;
    private String desktopError;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        preferences = getSharedPreferences("remote", MODE_PRIVATE);
        viewport = new FrameLayout(this);
        form = new ScrollView(this);
        form.setFillViewport(true);
        form.setBackground(new GradientDrawable(GradientDrawable.Orientation.TL_BR,
                new int[]{0xFF182A28, 0xFF101719, 0xFF131D20}));
        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER_VERTICAL);
        root.setPadding(dp(24), dp(18), dp(24), dp(18));
        form.addView(root);
        viewport.addView(form, new FrameLayout.LayoutParams(-1, -1));
        setContentView(viewport);

        LinearLayout columns = new LinearLayout(this);
        columns.setGravity(Gravity.CENTER_VERTICAL);
        root.addView(columns, new LinearLayout.LayoutParams(-1, -2));
        LinearLayout intro = new LinearLayout(this);
        intro.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams introParams = new LinearLayout.LayoutParams(0, -2, 0.95f);
        introParams.setMarginEnd(dp(22));
        columns.addView(intro, introParams);
        LinearLayout identity = new LinearLayout(this);
        identity.setGravity(Gravity.CENTER_VERTICAL);
        intro.addView(identity, new LinearLayout.LayoutParams(-1, -2));
        ImageView logo = new ImageView(this);
        logo.setImageResource(R.mipmap.ic_launcher);
        logo.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        LinearLayout.LayoutParams logoParams = new LinearLayout.LayoutParams(dp(34), dp(34));
        logoParams.setMarginEnd(dp(10));
        identity.addView(logo, logoParams);
        TextView brand = label(identity, "KPB Remote", 14, RemoteStyle.MINT, "sans-serif-medium");
        brand.setLetterSpacing(.045f);
        homeTitle = label(intro, "连接 Mac", 32, RemoteStyle.INK, "sans-serif-medium");
        homeTitle.setPadding(0, dp(12), 0, dp(10));
        homeTitle.setAccessibilityHeading(true);
        connectionStatus = label(intro, "在 Mac 上打开「配对掌机」。两台设备连接同一 Wi-Fi。", 15,
                RemoteStyle.MUTED, "sans-serif");

        connectionCard = new LinearLayout(this);
        connectionCard.setOrientation(LinearLayout.VERTICAL);
        connectionCard.setPadding(dp(16), dp(16), dp(16), dp(16));
        connectionCard.setBackground(RemoteStyle.round(this, RemoteStyle.CARD, 20, RemoteStyle.OUTLINE));
        columns.addView(connectionCard, new LinearLayout.LayoutParams(0, -2, 1.05f));
        quickPair = button("配对附近的 Mac", view -> chooseNearbyMac());
        manualOptions = button("手动连接", view -> {
            manualFields.setVisibility(manualFields.isShown() ? View.GONE : View.VISIBLE);
            updateControls();
        });
        manualFields = new LinearLayout(this);
        manualFields.setOrientation(LinearLayout.VERTICAL);
        connectionCard.addView(manualFields, new LinearLayout.LayoutParams(-1, -2));
        manualFields.setVisibility(View.GONE);
        host = entry("Mac 地址", InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        code = entry("32 位配对码", InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD);
        host.setText(preferences.getString("host", ""));
        code.setText(preferences.getString("code", ""));
        connect = button("连接 Mac", view -> toggleConnection());
        watch = button("重新进入桌面", view -> {
            wantsDesktop = true;
            openScreenWhenReady();
        });
        eventStatus = label(connectionCard, "", 13, RemoteStyle.MUTED, "sans-serif");
        eventStatus.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        eventStatus.setVisibility(View.GONE);
        eventStatus.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence text, int start, int count, int after) { }
            @Override public void onTextChanged(CharSequence text, int start, int before, int count) {
                eventStatus.setVisibility(text.length() == 0 ? View.GONE : View.VISIBLE);
            }
            @Override public void afterTextChanged(Editable value) { }
        });
        updateControls();
    }

    @Override protected void onStart() {
        super.onStart();
        discovery = new MacDiscovery(this, inputHandler, this::updateControls);
        discovery.start();
        if (!autoConnectAttempted) {
            autoConnectAttempted = true;
            String address = preferences.getString("host", "");
            byte[] secret = BridgeClient.parseCode(preferences.getString("code", ""));
            if (!address.isEmpty() && secret != null) {
                startConnection(address, secret, preferences.getString("macID", ""));
            }
        } else if (reconnectCredential != null && bridge == null) {
            inputHandler.postDelayed(reconnect, 900);
        }
    }

    @Override protected void onResume() {
        super.onResume();
        resumed = true;
        openScreenWhenReady();
    }

    @Override protected void onStop() {
        inputHandler.removeCallbacks(reconnect);
        if (pairingDialog != null) pairingDialog.dismiss();
        if (discovery != null) discovery.stop();
        discovery = null;
        super.onStop();
    }

    private void openScreen() {
        openScreen(true);
    }

    private void openScreen(boolean allowDetail) {
        if (bridge == null || !bridge.isReady() || screenReceiver != null) return;
        desktopError = null;
        stopCapture();
        eventStatus.setText("");
        if (videoPane == null) {
            videoPane = new FrameLayout(this);
            videoPane.setBackgroundColor(Color.BLACK);
            videoPane.setFocusableInTouchMode(true);
            previousUiVisibility = getWindow().getDecorView().getSystemUiVisibility();
            getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN
                    | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
            form.setVisibility(View.GONE);
            viewport.addView(videoPane, new FrameLayout.LayoutParams(-1, -1));
        }
        streamViewport = new ScreenViewport(this, (token, x, y) ->
                canControlPlayback() && bridge.sendTouchClick(token, x, y), zoom -> {
            if (bridge != null) bridge.sendViewportZoom(zoom);
        });
        videoPane.addView(streamViewport, 0, new FrameLayout.LayoutParams(-1, -1));

        if (reconnectFrame == null) showStreamLoading("正在连接 Mac 桌面…");
        videoPane.requestFocus();
        screenReceiver = new ScreenReceiver(streamViewport, bridge, allowDetail, (source, ended, message) -> {
            if (source != screenReceiver) return;
            if (ended) {
                if (source.requestedDetail() && !streamViewport.hasPresentedFrame() && wantsDesktop && resumed &&
                        bridge != null && bridge.isReady()) {
                    closeScreen(true, null);
                    openScreen(false);
                    return;
                }
                wantsDesktop = false;
                closeScreen(true, message);
            } else if (source.canControl()) {
                clearStreamLoading();
                streamViewport.setReconnecting(false);
                if (reconnectFrame != null) {
                    videoPane.removeView(reconnectFrame);
                    reconnectFrame = null;
                }
            } else {
                stopCapture();
                if (streamViewport.hasPresentedFrame()) {
                    clearStreamLoading();
                    streamViewport.setReconnecting(true);
                } else if (reconnectFrame == null) showStreamLoading(message);
            }
        });
        screenReceiver.start(this);
    }

    private void openScreenWhenReady() {
        if (wantsDesktop && resumed && hasWindowFocus() && devicePanel == null && pairingDialog == null) openScreen();
    }

    private void showStreamLoading(String message) {
        if (streamLoading == null) {
            streamLoading = new TextView(this);
            RemoteStyle.type(streamLoading, 14, RemoteStyle.INK, "sans-serif-medium");
            streamLoading.setPadding(dp(18), dp(12), dp(18), dp(12));
            streamLoading.setGravity(Gravity.CENTER);
            streamLoading.setBackground(RemoteStyle.round(this, RemoteStyle.CARD, 14, RemoteStyle.OUTLINE));
            streamLoading.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
            videoPane.addView(streamLoading, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));
        }
        streamLoading.setText(message);
    }

    private void closeScreen(boolean notify, String message) {
        if (videoPane == null) return;
        stopReceiver(notify);
        viewport.removeView(videoPane);
        videoPane = null;
        streamViewport = null;
        reconnectFrame = null;
        streamLoading = null;
        form.setVisibility(View.VISIBLE);
        getWindow().getDecorView().setSystemUiVisibility(previousUiVisibility);
        if (message != null) {
            desktopError = message;
            eventStatus.setText(message);
        }
        updateControls();
    }

    private void stopReceiver(boolean notify) {
        ScreenReceiver previous = screenReceiver;
        screenReceiver = null;
        stopCapture();
        if (previous != null) previous.close(notify);
    }

    private void clearStreamLoading() {
        if (streamLoading != null) videoPane.removeView(streamLoading);
        streamLoading = null;
    }

    private void preserveDesktopForReconnect() {
        if (reconnectFrame == null) {
            reconnectFrame = streamViewport;
            reconnectFrame.retainFrameForReconnect();
        }
        if (streamViewport != null && streamViewport != reconnectFrame) videoPane.removeView(streamViewport);
        clearStreamLoading();
        stopReceiver(false);
        streamViewport = null;
    }

    @Override
    public void screenAnswer(BridgeClient source, String sdp) {
        runOnUiThread(() -> {
            if (source == bridge && screenReceiver != null) screenReceiver.acceptAnswer(sdp);
        });
    }

    @Override
    public void screenStatus(BridgeClient source, boolean ended, String message) {
        runOnUiThread(() -> {
            if (source != bridge || screenReceiver == null) return;
            if (ended) {
                wantsDesktop = false;
                closeScreen(false, message);
            }
            else if (streamLoading != null) streamLoading.setText(message);
        });
    }

    @Override
    public void screenViewport(BridgeClient source, byte[] message) {
        runOnUiThread(() -> {
            if (source == bridge && streamViewport != null) {
                boolean ready = streamViewport.sourceReady();
                streamViewport.receiveViewport(message);
                if (ready && !streamViewport.sourceReady()) stopCapture();
            }
        });
    }

    @Override
    public void deviceAction(BridgeClient source, int action, String details) {
        runOnUiThread(() -> {
            if (source != bridge) return;
            if (action == BridgeClient.START_MENU_CONFIGURATION) {
                startOpensMenu = details.equals("1");
                if (!startOpensMenu) startMenuPress = null;
                return;
            }
            if (!hasWindowFocus() || isFinishing() || devicePanel != null) return;
            if (action == BridgeClient.KEY_GUIDE) {
                PadDialog panel = new PadDialog();
                panel.setTitle("键位提示");
                panel.setMessage(details);
                panel.setButton(AlertDialog.BUTTON_POSITIVE, "完成", (DialogInterface.OnClickListener) null);
                showDevicePanel(panel);
            } else if (action == BridgeClient.STREAM_CONTROLS) {
                showSessionMenu("");
                return;
            } else {
                return;
            }
        });
    }

    private void showSessionMenu(String key) {
        if (devicePanel != null) return;
        if (streamViewport != null && !key.isEmpty()) {
            streamViewport.actionFeedback(BridgeClient.ACTION_PULSE, "会话菜单", key);
        }
        showChoices("会话菜单", new String[]{"继续观看", "配对另一台 Mac", "退出远程桌面"}, choice -> {
            if (choice == 1) {
                disconnect();
                connectionStatus.setText("在新的 Mac 上打开「配对掌机」。");
            } else if (choice == 2) {
                disconnect();
                finish();
            }
        }, false);
    }

    private void showDevicePanel(PadDialog panel) {
        devicePanel = panel;
        panel.setOnDismissListener(dialog -> {
            if (devicePanel == panel) devicePanel = null;
            openScreenWhenReady();
        });
        panel.show();
    }

    private void showChoices(String title, String[] choices, IntConsumer choose, boolean cancelButton) {
        PadDialog panel = new PadDialog();
        panel.setTitle(title);
        ScrollView scroll = new ScrollView(this);
        LinearLayout rows = new LinearLayout(this);
        rows.setOrientation(LinearLayout.VERTICAL);
        rows.setPadding(dp(20), dp(10), dp(20), dp(12));
        scroll.addView(rows);
        for (int index = 0; index < choices.length; index++) {
            int choice = index;
            Button row = new Button(this);
            row.setText(choices[index]);
            row.setAllCaps(false);
            row.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
            styleButton(row, false);
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(-1, dp(44));
            if (index > 0) params.topMargin = dp(6);
            rows.addView(row, params);
            panel.choices.add(row);
            row.setOnClickListener(view -> {
                panel.dismiss();
                choose.accept(choice);
            });
            if (index == 0) panel.initialFocus = row;
        }
        panel.setView(scroll);
        if (cancelButton) panel.setButton(AlertDialog.BUTTON_NEGATIVE, "取消", (DialogInterface.OnClickListener) null);
        showDevicePanel(panel);
    }

    private void toggleConnection() {
        if (reconnectCredential != null) {
            disconnect();
            connectionStatus.setText("已断开");
            return;
        }
        String address = host.getText().toString().trim();
        String pairing = code.getText().toString().trim();
        byte[] secret = BridgeClient.parseCode(pairing);
        if (address.isEmpty() || secret == null) {
            connectionStatus.setText("请输入 Mac 地址和完整的 32 位配对码");
            return;
        }
        SharedPreferences.Editor settings = preferences.edit().putString("host", address).putString("code", pairing);
        if (manualFields.isShown() && (!address.equals(preferences.getString("host", ""))
                || !pairing.equals(preferences.getString("code", "")))) settings.remove("macID").remove("macName");
        settings.apply();
        startConnection(address, secret, manualFields.isShown() ? "" : preferences.getString("macID", ""));
    }

    private void startConnection(String address, byte[] secret, String macID) {
        wantsDesktop = true;
        desktopError = null;
        reconnectAddress = address;
        reconnectCredential = secret;
        reconnectMacID = macID;
        reconnectAttempts = 0;
        InputMethodManager keyboard = getSystemService(InputMethodManager.class);
        if (keyboard != null) keyboard.hideSoftInputFromWindow(root.getWindowToken(), 0);
        String macName = preferences.getString("macName", "");
        connectionStatus.setText(macName.isEmpty() ? "正在建立桌面连接…" : macName);
        eventStatus.setText("");
        if (!macID.isEmpty() && discoveredAddress() == null) inputHandler.postDelayed(reconnect, 1300);
        else connectRemembered();
        updateControls();
    }

    private String discoveredAddress() {
        if (discovery == null || reconnectMacID == null || reconnectMacID.isEmpty()) return null;
        for (MacDiscovery.Mac mac : discovery.results()) {
            if (mac.id.equals(reconnectMacID)) return mac.address;
        }
        return null;
    }

    private void connectRemembered() {
        if (reconnectCredential == null || bridge != null) return;
        String currentAddress = discoveredAddress();
        if (currentAddress == null || reconnectAttempts == 1) currentAddress = reconnectAddress;
        bridge = new BridgeClient(this);
        bridge.connect(currentAddress, reconnectCredential);
    }

    private void chooseNearbyMac() {
        List<MacDiscovery.Mac> nearby = discovery == null ? java.util.Collections.emptyList() : discovery.results();
        if (nearby.isEmpty()) {
            connectionStatus.setText("还没找到 Mac。请确认 Mac 上已打开 KPB Remote，两台设备在同一 Wi-Fi。");
        } else if (nearby.size() == 1) {
            pair(nearby.get(0));
        } else {
            String[] names = nearby.stream().map(mac -> mac.name).toArray(String[]::new);
            showChoices("选择 Mac", names, position -> pair(nearby.get(position)), true);
        }
    }

    private void pair(MacDiscovery.Mac mac) {
        if (pairingDialog != null || bridge != null) return;
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(20), dp(12), dp(20), 0);
        TextView hint = new TextView(this);
        hint.setText("正在连接，请先在 Mac 上点「配对掌机」…");
        hint.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        content.addView(hint);
        TextView progress = new TextView(this);
        progress.setTextSize(23);
        progress.setGravity(Gravity.CENTER);
        progress.setPadding(0, dp(16), 0, dp(12));
        content.addView(progress, new LinearLayout.LayoutParams(-1, -2));
        LinearLayout keypad = new LinearLayout(this);
        content.addView(keypad);
        keypad.setVisibility(View.GONE);

        PadDialog dialog = new PadDialog();
        dialog.setTitle(mac.name);
        dialog.setView(content);
        dialog.setButton(AlertDialog.BUTTON_NEGATIVE, "取消", (DialogInterface.OnClickListener) null);
        dialog.setButton(AlertDialog.BUTTON_NEUTRAL, "重输", (DialogInterface.OnClickListener) null);
        pairingDialog = dialog;
        StringBuilder sequence = new StringBuilder();
        QuickPairingClient pairing = new QuickPairingClient(mac.address, new QuickPairingClient.Listener() {
            @Override public void ready(boolean retry) {
                runOnUiThread(() -> {
                    if (pairingDialog != dialog) return;
                    hint.setText(retry ? "序列不匹配。请重新输入 Mac 上的按键。"
                            : "照着 Mac 上的提示按 A、B、X、Y。方向键向下可重输或取消。");
                    sequence.setLength(0);
                    progress.setText(dots(QuickPairingClient.CODE_LENGTH));
                    keypad.setVisibility(View.VISIBLE);
                    dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setEnabled(true);
                    keypad.getChildAt(0).requestFocus();
                });
            }

            @Override public void verifying(String verification) {
                runOnUiThread(() -> {
                    if (pairingDialog != dialog) return;
                    hint.setText("请对照 Mac 上的校验序列，一致后在 Mac 上确认。");
                    progress.setText(spaced(verification));
                });
            }

            @Override public void completed(byte[] credential) {
                runOnUiThread(() -> {
                    if (pairingDialog != dialog) return;
                    StringBuilder hex = new StringBuilder(32);
                    for (byte value : credential) {
                        hex.append(Character.forDigit((value >> 4) & 15, 16));
                        hex.append(Character.forDigit(value & 15, 16));
                    }
                    host.setText(mac.address);
                    code.setText(hex.toString());
                    preferences.edit().putString("host", mac.address).putString("code", hex.toString())
                            .putString("macName", mac.name).putString("macID", mac.id).apply();
                    manualFields.setVisibility(View.GONE);
                    dialog.dismiss();
                    startConnection(mac.address, credential, mac.id);
                });
            }

            @Override public void failed(String message) {
                runOnUiThread(() -> {
                    if (pairingDialog != dialog) return;
                    dialog.dismiss();
                    connectionStatus.setText(message);
                });
            }
        });
        java.util.function.IntConsumer enter = index -> {
            if (!keypad.isShown()) return;
            sequence.append(QuickPairingClient.BUTTONS.charAt(index));
            int remaining = QuickPairingClient.CODE_LENGTH - sequence.length();
            progress.setText(spaced(sequence.toString()) + (remaining > 0 ? " " + dots(remaining) : ""));
            if (remaining == 0) {
                keypad.setVisibility(View.GONE);
                dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setEnabled(false);
                dialog.getButton(AlertDialog.BUTTON_NEGATIVE).requestFocus();
                pairing.submit(sequence.toString());
            }
        };
        for (int i = 0; i < QuickPairingClient.BUTTONS.length(); i++) {
            int index = i;
            Button key = new Button(this);
            key.setText(String.valueOf(QuickPairingClient.BUTTONS.charAt(i)));
            styleButton(key, false);
            key.setOnClickListener(view -> enter.accept(index));
            keypad.addView(key, new LinearLayout.LayoutParams(0, -2, 1));
        }
        dialog.codeRow = keypad;
        dialog.enterCode = enter;
        dialog.setOnDismissListener(ignored -> {
            if (pairingDialog == dialog) pairingDialog = null;
            pairing.cancel();
        });
        dialog.show();
        Button reset = dialog.getButton(AlertDialog.BUTTON_NEUTRAL);
        reset.setEnabled(false);
        reset.setOnClickListener(view -> {
            sequence.setLength(0);
            progress.setText(dots(QuickPairingClient.CODE_LENGTH));
            if (keypad.isShown()) keypad.getChildAt(0).requestFocus();
        });
        pairing.start();
    }

    private static String dots(int count) {
        StringBuilder result = new StringBuilder();
        for (int i = 0; i < count; i++) result.append(i == 0 ? "·" : " ·");
        return result.toString();
    }

    private static String spaced(String code) {
        return String.join(" ", code.split(""));
    }

    @Override
    public void configured(BridgeClient source, int key) {
        runOnUiThread(() -> {
            if (source != bridge || key <= 0 || key >= KEY_NAMES.length) return;
            if (voiceKey != key) stopCapture();
            voiceKey = key;
            String resolved = discoveredAddress();
            if (resolved != null && resolved.equals(source.connectedAddress())) {
                reconnectAddress = resolved;
                host.setText(resolved);
                preferences.edit().putString("host", resolved).apply();
            }
            reconnectAttempts = 0;
            connectionStatus.setText("已连接到 Mac");
            updateControls();
            openScreenWhenReady();
        });
    }

    @Override
    public void status(BridgeClient source, int kind, String message) {
        runOnUiThread(() -> {
            if (source != bridge) return;
            if (kind == BridgeClient.VOICE_FINISHED && waitingForMac && streamViewport != null) {
                streamViewport.actionFeedback(BridgeClient.ACTION_PULSE, message, KEY_NAMES[voiceKey]);
            }
            if (kind == BridgeClient.STOP_CAPTURE || kind == BridgeClient.VOICE_FINISHED) {
                waitingForMac = false;
                if (streamViewport != null) streamViewport.setVoiceState(DesktopHud.VoiceState.IDLE);
            }
            if (kind == BridgeClient.STOP_CAPTURE && capture != null) capture.stop(true);
            if (desktopError == null || screenReceiver != null) eventStatus.setText(message);
            if ((kind == BridgeClient.INPUT_PAUSED || kind == BridgeClient.STOP_CAPTURE) && screenReceiver != null) {
                if (streamViewport != null && streamViewport.hasPresentedFrame()) {
                    streamViewport.actionFeedback(BridgeClient.ACTION_PULSE, message, "");
                } else {
                    Toast.makeText(this, message, Toast.LENGTH_SHORT).show();
                }
            }
        });
    }

    @Override
    public void actionFeedback(BridgeClient source, int phase, String title, String keys) {
        runOnUiThread(() -> {
            if (source == bridge && streamViewport != null && (hasWindowFocus() || phase == BridgeClient.ACTION_ENDED)) {
                streamViewport.actionFeedback(phase, title, keys);
            }
        });
    }

    @Override
    public void closed(BridgeClient source, String message) {
        runOnUiThread(() -> {
            if (source != bridge) return;
            boolean canRetry = reconnectCredential != null && reconnectAttempts < 3;
            boolean keepFrame = canRetry && resumed && wantsDesktop && videoPane != null &&
                    (reconnectFrame != null || (streamViewport != null && streamViewport.hasPresentedFrame()));
            closeConnection(keepFrame);
            if (!canRetry) {
                disconnect();
                connectionStatus.setText(message);
            } else {
                long delay = 900L * ++reconnectAttempts;
                connectionStatus.setText("正在重新连接 Mac… " + reconnectAttempts + "/3");
                if (discovery != null) inputHandler.postDelayed(reconnect, delay);
            }
        });
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        int code = event.getKeyCode();
        if (code == KeyEvent.KEYCODE_POWER || code == KeyEvent.KEYCODE_VOLUME_DOWN || code == KeyEvent.KEYCODE_VOLUME_UP) {
            return super.dispatchKeyEvent(event);
        }
        int key = mappedKey(event);
        int menuKey = code == KeyEvent.KEYCODE_DPAD_CENTER ? PadNavigation.A : key;
        PadDialog panel = activePanel();
        if (panel != null && hasWindowFocus() && panel.navigation.key(event, menuKey)) return true;
        if (videoPane == null && hasWindowFocus()
                && !(getCurrentFocus() instanceof EditText && (menuKey == 3 || menuKey == 4))
                && homeNavigation.key(event, menuKey)) return true;
        String token = "key:" + event.getDeviceId() + "/" + code + "/" + event.getScanCode();
        if (event.getAction() == KeyEvent.ACTION_UP) {
            if (token.equals(startMenuPress)) {
                startMenuPress = null;
                if (!event.isCanceled() && videoPane != null && hasWindowFocus()) showSessionMenu("START");
                return true;
            }
            if (release(token, event.isCanceled(), event.getEventTime())) return true;
            return super.dispatchKeyEvent(event);
        }
        if (event.getAction() != KeyEvent.ACTION_DOWN || preferences == null) return super.dispatchKeyEvent(event);
        if (key == 0 || key == 15 || key == 18 || key == 19 || key == 20) return super.dispatchKeyEvent(event);
        if (key == START_KEY && startOpensMenu && !heldKeys.contains(SELECT_KEY) && videoPane != null && hasWindowFocus()) {
            if (event.getRepeatCount() == 0) startMenuPress = token;
            return true;
        }
        if (!(key == voiceKey ? canStartVoice() : canControlPlayback())) return super.dispatchKeyEvent(event);
        if (event.getRepeatCount() == 0) press(token, key, event.getEventTime());
        return true;
    }

    @Override
    public boolean dispatchGenericMotionEvent(MotionEvent event) {
        if (!PadNavigation.isStickMotion(event)) return super.dispatchGenericMotionEvent(event);
        PadDialog panel = activePanel();
        if (panel != null && hasWindowFocus()) {
            reportRemoteAxes(event, false);
            panel.navigation.motion(event);
            return true;
        }
        if (videoPane == null && hasWindowFocus()) {
            reportRemoteAxes(event, false);
            homeNavigation.motion(event);
            return true;
        }
        boolean canControl = canControlPlayback();
        reportRemoteAxes(event, canControl);
        return canControl || super.dispatchGenericMotionEvent(event);
    }

    private void reportRemoteAxes(MotionEvent event, boolean canControl) {
        String source = "axis:" + event.getDeviceId() + "/";
        float horizontal = PadNavigation.stick(event, MotionEvent.AXIS_HAT_X, MotionEvent.AXIS_X);
        float vertical = PadNavigation.stick(event, MotionEvent.AXIS_HAT_Y, MotionEvent.AXIS_Y);
        axis(source, 1, -vertical, canControl);
        axis(source, 2, vertical, canControl);
        axis(source, 3, -horizontal, canControl);
        axis(source, 4, horizontal, canControl);
        axis(source, 11, Math.max(event.getAxisValue(MotionEvent.AXIS_LTRIGGER), event.getAxisValue(MotionEvent.AXIS_BRAKE)), canControl);
        axis(source, 12, Math.max(event.getAxisValue(MotionEvent.AXIS_RTRIGGER), event.getAxisValue(MotionEvent.AXIS_GAS)), canControl);
    }

    private boolean canControlPlayback() {
        return bridge != null && bridge.isReady() && screenReceiver != null && screenReceiver.canControl()
                && reconnectFrame == null && streamViewport.sourceReady() && activePanel() == null && hasWindowFocus();
    }

    private boolean canStartVoice() {
        return bridge != null && bridge.isReady() && hasWindowFocus()
                && activePanel() == null && (screenReceiver == null || canControlPlayback());
    }

    private void axis(String source, int key, float value, boolean canControl) {
        String token = source + key;
        if (value < 0.3f) {
            axesAwaitingRelease.remove(token);
            release(token, false, SystemClock.uptimeMillis());
        } else if (value > 0.6f) {
            if (!canControl) axesAwaitingRelease.add(token);
            else if (!axesAwaitingRelease.contains(token)) press(token, key, SystemClock.uptimeMillis());
        }
    }

    private void press(String token, int key, long time) {
        if (bridge == null || !bridge.isReady() || pressed.containsKey(token)) return;
        if (!(key == voiceKey ? canStartVoice() : canControlPlayback())) return;
        boolean alreadyPressed = pressed.containsValue(key);
        pressed.put(token, key);
        if (alreadyPressed) return;
        if (key == voiceKey) {
            if (key == DEFAULT_VOICE_KEY && token.startsWith("key:")) {
                r1DownAt = time;
                r1Pending = true;
                bridge.send(BridgeClient.VOICE_KEY_DOWN, (byte) key);
                inputHandler.postAtTime(beginR1Hold, time + R1_HOLD_MILLIS);
            } else {
                startCapture(key);
            }
        } else {
            heldKeys.add(key);
            sendHeldKeys();
            bridge.send(BridgeClient.KEY_TAP, (byte) key);
        }
    }

    private void recognizeR1Hold() {
        if (!r1Pending) return;
        r1Pending = false;
        if (voiceKey == DEFAULT_VOICE_KEY && pressed.containsValue(voiceKey) && canStartVoice()) startCapture(voiceKey);
    }

    private void startCapture(int key) {
        if (capture != null || waitingForMac) {
            eventStatus.setText("正在结束上一段语音，请松开后再按");
            return;
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            askMicrophonePermission();
            eventStatus.setText("请授权麦克风，授权后重新按住 " + KEY_NAMES[key]);
            return;
        }
        capturingKey = key;
        waitingForMac = true;
        capture = new MicrophoneCapture(bridge, key, (began, error) -> runOnUiThread(() -> {
            capture = null;
            capturingKey = 0;
            if (!began || error != null) {
                waitingForMac = false;
                if (streamViewport != null) streamViewport.setVoiceState(DesktopHud.VoiceState.IDLE);
            }
            if (error != null) {
                eventStatus.setText(error);
                if (screenReceiver != null) Toast.makeText(this, error, Toast.LENGTH_SHORT).show();
            }
            updateControls();
        }));
        eventStatus.setText("按住收音中 · " + KEY_NAMES[key]);
        if (streamViewport != null) streamViewport.setVoiceState(DesktopHud.VoiceState.RECORDING);
        capture.start();
        updateControls();
    }

    private boolean release(String token, boolean cancelled, long time) {
        Integer key = pressed.remove(token);
        if (key == null) return false;
        if (!pressed.containsValue(key)) {
            if (key == DEFAULT_VOICE_KEY && r1Pending) {
                r1Pending = false;
                inputHandler.removeCallbacks(beginR1Hold);
                if (!cancelled && time >= r1DownAt && time - r1DownAt < R1_HOLD_MILLIS && canStartVoice()) {
                    bridge.send(BridgeClient.VOICE_KEY_TAP, key.byteValue());
                }
            } else if (capture != null && key == capturingKey) {
                capture.stop(cancelled);
                if (streamViewport != null) streamViewport.setVoiceState(!cancelled && waitingForMac
                        ? DesktopHud.VoiceState.TRANSCRIBING : DesktopHud.VoiceState.IDLE);
            }
            if (heldKeys.remove(key)) {
                if (!cancelled && bridge != null) bridge.send(BridgeClient.KEY_RELEASE, key.byteValue());
                sendHeldKeys();
            }
        }
        return true;
    }

    private void sendHeldKeys() {
        inputHandler.removeCallbacks(refreshHeldKeys);
        if (bridge == null || !bridge.isReady()) return;
        byte[] packet = new byte[1 + heldKeys.size()];
        packet[0] = BridgeClient.HELD_KEYS;
        int index = 1;
        for (int key : heldKeys) packet[index++] = (byte) key;
        // Renew the held state so the Mac can stop moving if the connection silently stalls.
        if (bridge.send(packet) && !heldKeys.isEmpty()) inputHandler.postDelayed(refreshHeldKeys, 200);
    }

    private static int defaultKey(KeyEvent event) {
        switch (event.getKeyCode()) {
            case KeyEvent.KEYCODE_DPAD_UP: return 1;
            case KeyEvent.KEYCODE_DPAD_DOWN: return 2;
            case KeyEvent.KEYCODE_DPAD_LEFT: return 3;
            case KeyEvent.KEYCODE_DPAD_RIGHT: return 4;
            case KeyEvent.KEYCODE_BUTTON_A: return 5;
            case KeyEvent.KEYCODE_BUTTON_B: return 6;
            case KeyEvent.KEYCODE_BUTTON_X: return 7;
            case KeyEvent.KEYCODE_BUTTON_Y: return 8;
            case KeyEvent.KEYCODE_BUTTON_L1: return 9;
            case KeyEvent.KEYCODE_BUTTON_R1: return 10;
            case KeyEvent.KEYCODE_BUTTON_L2: return 11;
            case KeyEvent.KEYCODE_BUTTON_R2: return 12;
            case KeyEvent.KEYCODE_BUTTON_START: return 13;
            case KeyEvent.KEYCODE_BUTTON_SELECT: return 14;
            case KeyEvent.KEYCODE_BUTTON_MODE: return 16;
            case KeyEvent.KEYCODE_BACK: return event.isFromSource(InputDevice.SOURCE_GAMEPAD) ? 17 : 0;
            case KeyEvent.KEYCODE_EQUALS: return event.isFromSource(InputDevice.SOURCE_GAMEPAD) ? 18 : 0;
            default: return 0;
        }
    }

    private int mappedKey(KeyEvent event) {
        if (preferences == null) return defaultKey(event);
        // Keep hardware overrides saved by earlier releases.
        return preferences.getInt("key/" + event.getKeyCode() + "/" + event.getScanCode(), defaultKey(event));
    }

    private void askMicrophonePermission() {
        requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, AUDIO_PERMISSION);
    }

    @Override public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(requestCode, permissions, results);
        if (requestCode != AUDIO_PERMISSION) return;
        if (results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED) {
            eventStatus.setText("麦克风已授权，重新按住 " + KEY_NAMES[voiceKey] + " 开始录音");
        } else {
            eventStatus.setText("请在 Android 的 KPB Remote 应用权限中开启麦克风");
        }
    }

    private void disconnect() {
        inputHandler.removeCallbacks(reconnect);
        reconnectCredential = null;
        wantsDesktop = false;
        desktopError = null;
        startOpensMenu = false;
        closeConnection(false);
    }

    private void closeConnection(boolean keepFrame) {
        if (keepFrame) preserveDesktopForReconnect();
        else if (videoPane != null) closeScreen(false, null);
        else stopCapture();
        BridgeClient old = bridge;
        bridge = null;
        if (!keepFrame && devicePanel != null) devicePanel.dismiss();
        axesAwaitingRelease.clear();
        waitingForMac = false;
        if (old != null) old.close();
        updateControls();
    }

    private void stopCapture() {
        if (streamViewport != null) {
            streamViewport.setVoiceState(DesktopHud.VoiceState.IDLE);
            streamViewport.clearHeldFeedback();
        }
        inputHandler.removeCallbacks(beginR1Hold);
        r1Pending = false;
        for (String token : pressed.keySet()) if (token.startsWith("axis:")) axesAwaitingRelease.add(token);
        pressed.clear();
        if (!heldKeys.isEmpty()) {
            heldKeys.clear();
            sendHeldKeys();
        }
        startMenuPress = null;
        if (capture != null) capture.stop(true);
        else if (bridge != null) bridge.send(BridgeClient.VOICE_CANCEL);
    }

    @Override
    protected void onPause() {
        resumed = false;
        stopCapture();
        closeScreen(true, null);
        super.onPause();
    }

    @Override
    public void onBackPressed() {
        if (videoPane != null) showSessionMenu("");
        else if (reconnectCredential != null && (bridge == null || !bridge.isReady())) {
            toggleConnection();
        }
        else if (manualFields.isShown()) {
            InputMethodManager keyboard = getSystemService(InputMethodManager.class);
            if (keyboard != null) keyboard.hideSoftInputFromWindow(root.getWindowToken(), 0);
            manualFields.setVisibility(View.GONE);
            manualOptions.requestFocus();
            updateControls();
        } else super.onBackPressed();
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (!hasFocus && streamViewport != null) streamViewport.cancelTap();
        if (!hasFocus) {
            homeNavigation.clearPresses();
            stopCapture();
        } else {
            ensureHomeFocus();
            openScreenWhenReady();
        }
    }

    @Override
    protected void onDestroy() {
        disconnect();
        super.onDestroy();
    }

    private void updateControls() {
        boolean connecting = reconnectCredential != null;
        boolean connected = bridge != null && bridge.isReady();
        String remembered = preferences.getString("macName", "");
        boolean hasSavedHost = !host.getText().toString().isEmpty();
        host.setEnabled(!connecting);
        code.setEnabled(!connecting);
        homeTitle.setText(desktopError != null ? "桌面暂不可用" :
                (connecting ? (connected ? "Mac 已连接" : "正在连接") : "连接 Mac"));
        quickPair.setVisibility(connecting ? View.GONE : View.VISIBLE);
        quickPair.setText(hasSavedHost ? "配对另一台 Mac" : "配对附近的 Mac");
        styleButton(quickPair, !hasSavedHost);
        manualOptions.setVisibility(connecting ? View.GONE : View.VISIBLE);
        connect.setVisibility(connecting || manualFields.isShown() || hasSavedHost
                ? View.VISIBLE : View.GONE);
        connect.setText(connecting ? (connected ? "断开连接" : "取消连接") : (remembered.isEmpty() || manualFields.isShown()
                ? "连接 Mac" : "连接 " + remembered));
        watch.setEnabled(connected);
        watch.setVisibility(connected && screenReceiver == null && !wantsDesktop ? View.VISIBLE : View.GONE);
        styleButton(watch, true);
        styleButton(connect, !connecting && (hasSavedHost || manualFields.isShown()));
        ensureHomeFocus();
    }

    private View[] homeControls() { return new View[]{quickPair, manualOptions, host, code, connect, watch}; }

    private PadDialog activePanel() { return pairingDialog != null ? pairingDialog : devicePanel; }

    private void ensureHomeFocus() {
        if (videoPane != null || host == null || watch == null) return;
        View[] controls = homeControls();
        View focused = getCurrentFocus();
        for (View control : controls) {
            if (control == focused && PadNavigation.eligible(control)) return;
        }
        if (PadNavigation.eligible(watch)) {
            watch.requestFocus();
            return;
        }
        for (View control : controls) {
            if (PadNavigation.eligible(control) && control.requestFocus()) return;
        }
    }

    private void moveHomeFocus(int direction) {
        ensureHomeFocus();
        View current = getCurrentFocus();
        if (current != null) PadNavigation.moveAlong(homeControls(), current, direction);
    }

    private Runnable homeFaceAction(int button) {
        if (button == PadNavigation.B) return () -> { if (videoPane == null) onBackPressed(); };
        if (button != PadNavigation.A) return null;
        ensureHomeFocus();
        View focused = getCurrentFocus();
        return () -> {
            if (videoPane != null || !PadNavigation.eligible(focused) || !focused.hasFocus()) return;
            if (focused instanceof EditText) {
                InputMethodManager keyboard = getSystemService(InputMethodManager.class);
                if (keyboard != null) keyboard.showSoftInput(focused, InputMethodManager.SHOW_IMPLICIT);
            } else {
                focused.performClick();
            }
        };
    }

    private final class PadDialog extends AlertDialog {
        private final PadNavigation navigation = new PadNavigation(this::moveFocus, this::faceAction);
        private final List<View> choices = new ArrayList<>();
        private View initialFocus;
        private LinearLayout codeRow;
        private IntConsumer enterCode;

        PadDialog() { super(MainActivity.this); }

        @Override public void show() {
            super.show();
            for (int which : new int[]{BUTTON_POSITIVE, BUTTON_NEGATIVE, BUTTON_NEUTRAL}) {
                Button button = getButton(which);
                if (button != null) styleButton(button, false);
            }
            ensureFocus();
        }

        private void ensureFocus() {
            if (PadNavigation.eligible(initialFocus)) initialFocus.requestFocus();
            else if (PadNavigation.eligible(getButton(BUTTON_POSITIVE))) getButton(BUTTON_POSITIVE).requestFocus();
            else if (PadNavigation.eligible(getButton(BUTTON_NEGATIVE))) getButton(BUTTON_NEGATIVE).requestFocus();
        }

        private void moveFocus(int direction) {
            View current = getCurrentFocus();
            if (!PadNavigation.eligible(current)) {
                ensureFocus();
                return;
            }
            if (!choices.isEmpty()) {
                View[] options = choices.toArray(new View[choices.size() + 1]);
                options[choices.size()] = getButton(BUTTON_NEGATIVE);
                PadNavigation.moveAlong(options, current, direction);
                return;
            }
            if (codeRow != null && codeRow.isShown()) {
                if (current.getParent() == codeRow && direction == View.FOCUS_DOWN) {
                    getButton(BUTTON_NEUTRAL).requestFocus();
                    return;
                }
                if (current.getParent() != codeRow && direction == View.FOCUS_UP) {
                    codeRow.getChildAt(0).requestFocus();
                    return;
                }
            }
            View next = current.focusSearch(direction);
            if (PadNavigation.eligible(next) && next.isClickable()) next.requestFocus();
        }

        private Runnable faceAction(int button) {
            View focused = getCurrentFocus();
            // A/B/X/Y are code letters while the pairing keypad is active.
            if (codeRow != null && codeRow.isShown() && focused != null && focused.getParent() == codeRow) {
                return () -> enterCode.accept(button - PadNavigation.A);
            }
            if (button == PadNavigation.B) return this::cancel;
            if (button != PadNavigation.A) return null;
            if (!PadNavigation.eligible(focused)) ensureFocus();
            View action = getCurrentFocus();
            return () -> {
                if (PadNavigation.eligible(action) && action.hasFocus()) action.performClick();
            };
        }

        @Override public boolean dispatchKeyEvent(KeyEvent event) {
            int key = event.getKeyCode() == KeyEvent.KEYCODE_DPAD_CENTER ? PadNavigation.A : mappedKey(event);
            return navigation.key(event, key) || super.dispatchKeyEvent(event);
        }

        @Override public boolean dispatchGenericMotionEvent(MotionEvent event) {
            if (!PadNavigation.isStickMotion(event)) return super.dispatchGenericMotionEvent(event);
            reportRemoteAxes(event, false);
            navigation.motion(event);
            return true;
        }
    }

    private TextView label(LinearLayout parent, String text, int size, int color, String font) {
        TextView view = new TextView(this);
        view.setText(text);
        RemoteStyle.type(view, size, color, font);
        view.setLineSpacing(dp(2), 1.0f);
        parent.addView(view, new LinearLayout.LayoutParams(-1, -2));
        return view;
    }

    private EditText entry(String hint, int inputType) {
        EditText view = new EditText(this);
        view.setHint(hint);
        view.setSingleLine(true);
        view.setInputType(inputType);
        view.setTextSize(15);
        manualFields.addView(view, new LinearLayout.LayoutParams(-1, -2));
        return view;
    }

    private Button button(String text, View.OnClickListener listener) {
        Button view = new Button(this);
        view.setText(text);
        view.setAllCaps(false);
        if (listener != null) view.setOnClickListener(listener);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(-1, dp(44));
        params.bottomMargin = dp(8);
        connectionCard.addView(view, params);
        styleButton(view, text.equals("配对附近的 Mac"));
        return view;
    }

    private void styleButton(Button view, boolean primary) {
        view.setFocusableInTouchMode(true);
        if (Boolean.valueOf(primary).equals(view.getTag())) return;
        view.setTag(primary);
        view.setBackground(RemoteStyle.button(this, primary));
        RemoteStyle.type(view, 14, primary ? RemoteStyle.DARK : RemoteStyle.INK, "sans-serif-medium");
        view.setPadding(dp(10), 0, dp(10), 0);
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }
}
