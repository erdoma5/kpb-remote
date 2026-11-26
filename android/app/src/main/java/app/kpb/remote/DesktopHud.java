package app.kpb.remote;

import android.content.Context;
import android.os.SystemClock;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;

final class DesktopHud extends FrameLayout {
    enum VoiceState { IDLE, RECORDING, TRANSCRIBING }

    private static final long SOURCE_PREVIEW_MS = 1700;
    private static final long HINT_DURATION_MS = 3000;
    private static final long HINT_FADE_MS = 230;
    private static final long ACTION_DURATION_MS = 1050;
    private static final long HELD_MINIMUM_MS = 480;

    private static final class Action {
        final String title, keys;

        Action(String title, String keys) {
            this.title = title;
            this.keys = keys;
        }
    }

    private final LinearLayout header;
    private final LinearLayout actionBadge;
    private final TextView source, state, hints, notice;
    private final TextView actionTitle, actionKeys;
    private final ImageView recordingMic;
    private final int rowHeight, recordingSize, edgeInset;
    private final Runnable hideNotice = this::updateVisibility;
    private final Runnable fadeHints = this::fadeHints;
    private final Runnable expireAction = this::updateVisibility;
    private int topBand, bottomBand;
    private boolean videoReady, switching, reconnecting, hintActive;
    private boolean firstSource = true;
    private VoiceState voice = VoiceState.IDLE;
    private String current = "Mac 桌面";
    private long showNoticeUntil;
    private Action pulse, heldAction, touchAction;
    private long pulseUntil, heldSince;
    private boolean actionShown;

    DesktopHud(Context context) {
        super(context);
        rowHeight = RemoteStyle.dp(context, 30);
        edgeInset = RemoteStyle.dp(context, 12);
        recordingSize = RemoteStyle.dp(context, 24);

        header = new LinearLayout(context);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(edgeInset, 0, edgeInset, 0);
        source = text(context, 13, RemoteStyle.INK, "sans-serif-medium");
        source.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        header.addView(source, new LinearLayout.LayoutParams(0, -2, 1));
        state = text(context, 12, RemoteStyle.MUTED, "sans-serif-medium");
        state.setPadding(edgeInset, 0, 0, 0);
        state.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        header.addView(state, new LinearLayout.LayoutParams(-2, -2));
        addView(header, new LayoutParams(-1, rowHeight, Gravity.TOP));

        hints = text(context, 12, RemoteStyle.MUTED, "sans-serif");
        hints.setGravity(Gravity.CENTER);
        addView(hints, new LayoutParams(-1, rowHeight, Gravity.BOTTOM));

        notice = text(context, 12, RemoteStyle.INK, "sans-serif-medium");
        notice.setPadding(edgeInset, 0, edgeInset, 0);
        notice.setGravity(Gravity.CENTER);
        notice.setBackground(RemoteStyle.round(context, 0xEB182523, 10, 0));
        LayoutParams params = new LayoutParams(-2, rowHeight, Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        params.topMargin = RemoteStyle.dp(context, 8);
        addView(notice, params);

        actionBadge = new LinearLayout(context);
        actionBadge.setGravity(Gravity.CENTER_VERTICAL);
        int pad = RemoteStyle.dp(context, 9);
        actionBadge.setPadding(pad, 0, pad, 0);
        actionBadge.setBackground(RemoteStyle.round(context, 0xF12C2C2E, 10, 0xFF48484A));
        actionBadge.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        actionTitle = text(context, 13, RemoteStyle.INK, "sans-serif-medium");
        actionTitle.setMaxWidth(RemoteStyle.dp(context, 186));
        actionBadge.addView(actionTitle, new LinearLayout.LayoutParams(-2, -2));
        actionKeys = text(context, 11, RemoteStyle.ACCENT_TEXT, "sans-serif-medium");
        actionKeys.setMaxWidth(RemoteStyle.dp(context, 108));
        actionKeys.setPadding(pad, 0, 0, 0);
        actionBadge.addView(actionKeys, new LinearLayout.LayoutParams(-2, -2));
        actionTitle.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        actionKeys.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        LayoutParams feedback = new LayoutParams(-2, rowHeight, Gravity.TOP | Gravity.END);
        feedback.setMarginEnd(edgeInset);
        addView(actionBadge, feedback);
        actionBadge.setVisibility(View.GONE);

        recordingMic = new ImageView(context);
        recordingMic.setImageResource(R.drawable.ic_recording_mic);
        recordingMic.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        recordingMic.setContentDescription("录音中");
        recordingMic.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        recordingMic.setBackground(RemoteStyle.round(context, RemoteStyle.ACCENT, 12, 0));
        LayoutParams mic = new LayoutParams(recordingSize, recordingSize, Gravity.TOP | Gravity.END);
        mic.setMarginEnd(edgeInset);
        addView(recordingMic, mic);
        updateVisibility();
    }

    void setSource(int index, int total, int mask, String name) {
        String label = index == 0 ? name : index + " / " + total;
        source.setContentDescription(index == 0 ? name : "第 " + index + " 屏，共 " + total + " 屏，" + name);
        List<String> shortcuts = new ArrayList<>(3);
        if (total > 1) {
            if ((mask & 4) != 0) shortcuts.add("L2 上一屏");
            else if ((mask & 1) != 0) shortcuts.add("1 上一屏");
            if ((mask & 8) != 0) shortcuts.add("R2 下一屏");
            else if ((mask & 2) != 0) shortcuts.add("2 下一屏");
        }
        if ((mask & 16) != 0) shortcuts.add("Select + Start 窗口总览");
        hints.setText(String.join("  ·  ", shortcuts));
        if (firstSource || !current.equals(label)) {
            current = label;
            firstSource = false;
            showNoticeUntil = SystemClock.uptimeMillis() + SOURCE_PREVIEW_MS;
            removeCallbacks(hideNotice);
            postDelayed(hideNotice, SOURCE_PREVIEW_MS);

            removeCallbacks(fadeHints);
            hints.animate().cancel();
            hints.setAlpha(1f);
            hintActive = hints.length() > 0;
            if (hintActive) postDelayed(fadeHints, HINT_DURATION_MS);
        }
        updateVisibility();
    }

    void setVoiceState(VoiceState value) {
        if (voice == value) return;
        voice = value;
        updateVisibility();
    }

    void setReconnecting(boolean value) {
        if (reconnecting == value) return;
        reconnecting = value;
        if (value) {
            pulse = heldAction = touchAction = null;
            removeCallbacks(expireAction);
        }
        updateVisibility();
    }

    void actionFeedback(int phase, String title, String keys) {
        if (reconnecting) return;
        long now = SystemClock.uptimeMillis();
        if (pulseUntil <= now) pulse = null;
        if (phase == BridgeClient.ACTION_ENDED) {
            long remainder = heldSince + HELD_MINIMUM_MS - now;
            if (heldAction != null && pulse == null && remainder > 0) setPulse(heldAction, remainder);
            heldAction = null;
        } else if (!title.isEmpty()) {
            Action next = new Action(title, keys);
            if (phase == BridgeClient.ACTION_PULSE) {
                setPulse(next, ACTION_DURATION_MS);
            } else if (phase == BridgeClient.ACTION_HELD) {
                heldAction = next;
                heldSince = now;
                if (pulse != null && pulse.keys.equals(keys)) pulse = null;
            }
        }
        updateVisibility();
    }

    void clearHeldAction() {
        heldAction = null;
        updateVisibility();
    }

    void setTouchAction(String title) {
        touchAction = title.isEmpty() ? null : new Action(title, "");
        updateVisibility();
    }

    private void setPulse(Action action, long duration) {
        pulse = action;
        pulseUntil = SystemClock.uptimeMillis() + duration;
        removeCallbacks(expireAction);
        postDelayed(expireAction, duration);
    }

    void place(float top, float bottom, boolean ready, boolean changing) {
        int nextTop = Math.round(top), nextBottom = Math.round(bottom);
        if (nextTop == topBand && nextBottom == bottomBand && videoReady == ready && switching == changing) return;
        topBand = nextTop;
        bottomBand = nextBottom;
        videoReady = ready;
        switching = changing;
        updateVisibility();
    }

    private void fadeHints() {
        if (hints.getVisibility() == View.VISIBLE) {
            hints.animate().alpha(0).setDuration(HINT_FADE_MS).withEndAction(() -> {
                hintActive = false;
                updateVisibility();
            }).start();
        } else {
            hintActive = false;
            updateVisibility();
        }
    }

    private void updateVisibility() {
        long now = SystemClock.uptimeMillis();
        if (pulseUntil <= now) pulse = null;
        boolean showHeader = videoReady && topBand >= rowHeight;
        boolean recording = voice == VoiceState.RECORDING && !reconnecting && !switching;
        Action action = pulse != null ? pulse : (heldAction != null ? heldAction : touchAction);
        boolean showAction = videoReady && !reconnecting && action != null;
        boolean showHints = videoReady && hintActive && !switching && !reconnecting &&
                bottomBand >= rowHeight && hints.length() > 0;
        String status = reconnecting ? "正在重连…" : switching ? "正在切屏…" :
                voice == VoiceState.TRANSCRIBING ? "转写中…" : "";
        if (!TextUtils.equals(source.getText(), current)) source.setText(current);
        if (!TextUtils.equals(state.getText(), status)) state.setText(status);
        header.setTranslationY(Math.max(0, (topBand - rowHeight) / 2f));
        hints.setTranslationY(-Math.max(0, (bottomBand - rowHeight) / 2f));
        recordingMic.setTranslationY(showHeader ? (topBand - recordingSize) / 2f : edgeInset);
        visible(header, showHeader);
        visible(state, !showAction && status.length() > 0);
        visible(hints, showHints);
        visible(recordingMic, videoReady && recording);

        String badge = status.isEmpty() ? current : status;
        if (!TextUtils.equals(notice.getText(), badge)) notice.setText(badge);
        visible(notice, videoReady && !showHeader && !showAction &&
                (!status.isEmpty() || showNoticeUntil > now));
        placeActionBadge(showAction ? action : null, showHeader, recording);
    }

    private void placeActionBadge(Action action, boolean inTopBand, boolean recording) {
        if (action != null) {
            if (!TextUtils.equals(actionTitle.getText(), action.title) || !TextUtils.equals(actionKeys.getText(), action.keys)) {
                actionTitle.setText(action.title);
                actionKeys.setText(action.keys);
                actionBadge.setContentDescription(action.keys.isEmpty() ? action.title : action.title + "，" + action.keys);
            }
            visible(actionKeys, !action.keys.isEmpty());
            actionBadge.setTranslationY(inTopBand ? (topBand - rowHeight) / 2f : edgeInset);
            actionBadge.setTranslationX(recording ? -(recordingSize + edgeInset / 2f) : 0);
        }
        boolean show = action != null;
        if (show == actionShown) return;
        actionShown = show;
        actionBadge.animate().cancel();
        if (show) {
            actionBadge.setAlpha(1);
            actionBadge.setVisibility(View.VISIBLE);
        } else {
            actionBadge.animate().alpha(0).setDuration(145)
                    .withEndAction(() -> { if (!actionShown) actionBadge.setVisibility(View.GONE); }).start();
        }
    }

    @Override protected void onDetachedFromWindow() {
        removeCallbacks(hideNotice);
        removeCallbacks(fadeHints);
        removeCallbacks(expireAction);
        hints.animate().cancel();
        actionBadge.animate().cancel();
        super.onDetachedFromWindow();
    }

    private static void visible(View view, boolean shown) {
        int value = shown ? View.VISIBLE : View.GONE;
        if (view.getVisibility() != value) view.setVisibility(value);
    }

    private static TextView text(Context context, int size, int color, String font) {
        TextView view = new TextView(context);
        RemoteStyle.type(view, size, color, font);
        view.setSingleLine(true);
        view.setEllipsize(TextUtils.TruncateAt.END);
        return view;
    }
}
