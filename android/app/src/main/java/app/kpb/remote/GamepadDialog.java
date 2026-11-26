package app.kpb.remote;

import android.app.AlertDialog;
import android.content.Context;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.widget.Button;

import java.util.ArrayList;
import java.util.List;
import java.util.function.BiConsumer;
import java.util.function.IntConsumer;
import java.util.function.ToIntFunction;

final class GamepadDialog extends AlertDialog {
    final List<Button> choices = new ArrayList<>();
    View initialFocus;
    IntConsumer enterCode;

    private final PadNavigation navigation = new PadNavigation(this::moveFocus, this::faceAction);
    private final ToIntFunction<KeyEvent> keyMapper;
    private final BiConsumer<MotionEvent, Boolean> axisReporter;

    GamepadDialog(Context context, ToIntFunction<KeyEvent> keyMapper, BiConsumer<MotionEvent, Boolean> axisReporter) {
        super(context);
        this.keyMapper = keyMapper;
        this.axisReporter = axisReporter;
    }

    @Override public void show() {
        super.show();
        for (int which : new int[]{BUTTON_POSITIVE, BUTTON_NEGATIVE, BUTTON_NEUTRAL}) {
            Button button = getButton(which);
            if (button != null) RemoteStyle.styleButton(button, false);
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
        View next = current.focusSearch(direction);
        if (PadNavigation.eligible(next) && next.isClickable()) next.requestFocus();
    }

    private Runnable faceAction(int button) {
        View focused = getCurrentFocus();
        if (enterCode != null && button >= PadNavigation.A && button <= PadNavigation.Y) {
            return () -> enterCode.accept(button - PadNavigation.A);
        }
        if (button == PadNavigation.B) return this::cancel;
        if (button != PadNavigation.A) return null;
        if (!PadNavigation.eligible(focused)) ensureFocus();
        View action = getCurrentFocus();
        return () -> {
            if (action != null && action.isClickable() && action.hasFocus()) action.performClick();
        };
    }

    boolean navigateKey(KeyEvent event, int key) { return navigation.key(event, key); }
    void navigateMotion(MotionEvent event) { navigation.motion(event); }

    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        int key = event.getKeyCode() == KeyEvent.KEYCODE_DPAD_CENTER ? PadNavigation.A : keyMapper.applyAsInt(event);
        return navigation.key(event, key) || super.dispatchKeyEvent(event);
    }

    @Override public boolean dispatchGenericMotionEvent(MotionEvent event) {
        if (!PadNavigation.isStickMotion(event)) return super.dispatchGenericMotionEvent(event);
        axisReporter.accept(event, false);
        navigation.motion(event);
        return true;
    }
}
