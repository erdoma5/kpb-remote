package app.kpb.remote;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.util.function.BiConsumer;
import java.util.function.IntConsumer;
import java.util.function.ToIntFunction;

final class QuickPairingController {
    interface Listener {
        void paired(MacDiscovery.Mac mac, byte[] credential);
        void failed(String message);
    }

    private final Activity activity;
    private final ToIntFunction<KeyEvent> keyMapper;
    private final BiConsumer<MotionEvent, Boolean> axisReporter;
    private final Listener listener;
    private GamepadDialog pairingDialog;

    QuickPairingController(Activity activity, ToIntFunction<KeyEvent> keyMapper,
                           BiConsumer<MotionEvent, Boolean> axisReporter, Listener listener) {
        this.activity = activity;
        this.keyMapper = keyMapper;
        this.axisReporter = axisReporter;
        this.listener = listener;
    }

    boolean isShowing() { return pairingDialog != null; }
    GamepadDialog dialog() { return pairingDialog; }
    void dismiss() {
        if (pairingDialog != null) pairingDialog.dismiss();
    }

    void pair(MacDiscovery.Mac mac) {
        if (pairingDialog != null) return;
        LinearLayout content = new LinearLayout(activity);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(20), dp(12), dp(20), 0);
        TextView hint = new TextView(activity);
        hint.setText("正在连接 Mac，请先在 Mac 上选择「配对掌机」…");
        hint.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        content.addView(hint);
        TextView progress = new TextView(activity);
        progress.setTextSize(23);
        progress.setGravity(Gravity.CENTER);
        progress.setPadding(0, dp(16), 0, dp(12));
        progress.setVisibility(View.GONE);
        content.addView(progress, new LinearLayout.LayoutParams(-1, -2));

        GamepadDialog dialog = new GamepadDialog(activity, keyMapper, axisReporter);
        dialog.setTitle(mac.name);
        dialog.setView(content);
        dialog.setButton(AlertDialog.BUTTON_NEGATIVE, "取消", (DialogInterface.OnClickListener) null);
        pairingDialog = dialog;
        StringBuilder sequence = new StringBuilder();
        IntConsumer[] enterHolder = new IntConsumer[1];
        QuickPairingClient pairing = new QuickPairingClient(mac.address, new QuickPairingClient.Listener() {
            @Override public void ready(boolean retry) {
                activity.runOnUiThread(() -> {
                    if (pairingDialog != dialog) return;
                    hint.setText(retry ? "序列不匹配，请按 Mac 屏幕提示重新输入。"
                            : "按 Mac 屏幕提示，用掌机实体 A / B / X / Y 依次输入 6 个按键。");
                    sequence.setLength(0);
                    progress.setText(dots(QuickPairingClient.CODE_LENGTH));
                    progress.setVisibility(View.VISIBLE);
                    dialog.enterCode = enterHolder[0];
                });
            }

            @Override public void verifying(String verification) {
                activity.runOnUiThread(() -> {
                    if (pairingDialog != dialog) return;
                    dialog.enterCode = null;
                    hint.setText("按键正确，正在自动完成配对…");
                    progress.setVisibility(View.GONE);
                });
            }

            @Override public void completed(byte[] credential) {
                activity.runOnUiThread(() -> {
                    if (pairingDialog != dialog) return;
                    dialog.dismiss();
                    listener.paired(mac, credential);
                });
            }

            @Override public void failed(String message) {
                activity.runOnUiThread(() -> {
                    if (pairingDialog != dialog) return;
                    dialog.dismiss();
                    listener.failed(message);
                });
            }
        });
        IntConsumer enter = index -> {
            if (dialog.enterCode == null || sequence.length() >= QuickPairingClient.CODE_LENGTH) return;
            sequence.append(QuickPairingClient.BUTTONS.charAt(index));
            int remaining = QuickPairingClient.CODE_LENGTH - sequence.length();
            progress.setText(spaced(sequence.toString()) + (remaining > 0 ? " " + dots(remaining) : ""));
            if (remaining == 0) {
                dialog.enterCode = null;
                progress.setVisibility(View.GONE);
                pairing.submit(sequence.toString());
            }
        };
        enterHolder[0] = enter;
        dialog.setOnDismissListener(ignored -> {
            dialog.enterCode = null;
            if (pairingDialog == dialog) pairingDialog = null;
            pairing.cancel();
        });
        dialog.show();
        pairing.start();
    }

    private int dp(int value) { return RemoteStyle.dp(activity, value); }

    private static String dots(int count) {
        StringBuilder result = new StringBuilder();
        for (int i = 0; i < count; i++) result.append(i == 0 ? "·" : " ·");
        return result.toString();
    }

    private static String spaced(String code) {
        return String.join(" ", code.split(""));
    }
}
