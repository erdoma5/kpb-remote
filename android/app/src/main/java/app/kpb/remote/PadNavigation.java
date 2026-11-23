package app.kpb.remote;

import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;

import java.util.HashMap;
import java.util.Map;
import java.util.function.IntConsumer;
import java.util.function.IntFunction;

/** Routes controller gestures to the focused Android window. */
final class PadNavigation {
    static final int A = 5;
    static final int B = 6;
    static final int X = 7;
    static final int Y = 8;

    private final IntConsumer move;
    private final IntFunction<Runnable> faceAction;
    private final Map<String, Runnable> pressed = new HashMap<>();
    private final Map<Integer, Integer> sticks = new HashMap<>();

    PadNavigation(IntConsumer move, IntFunction<Runnable> faceAction) {
        this.move = move;
        this.faceAction = faceAction;
    }

    boolean key(KeyEvent event, int button) {
        int direction = direction(button);
        if (direction != 0) {
            if (event.getAction() == KeyEvent.ACTION_DOWN) move.accept(direction);
            return true;
        }
        if (button < A || button > Y) return false;

        String token = event.getDeviceId() + "/" + event.getKeyCode() + "/" + event.getScanCode();
        if (event.getAction() == KeyEvent.ACTION_UP) {
            Runnable action = pressed.remove(token);
            if (action != null && !event.isCanceled()) action.run();
            return action != null || button <= B;
        }
        if (event.getAction() != KeyEvent.ACTION_DOWN) return false;
        if (event.getRepeatCount() > 0) return pressed.containsKey(token) || button <= B;
        Runnable action = faceAction.apply(button);
        if (action == null) return button <= B;
        pressed.put(token, action);
        return true;
    }

    void motion(MotionEvent event) {
        float x = stick(event, MotionEvent.AXIS_HAT_X, MotionEvent.AXIS_X);
        float y = stick(event, MotionEvent.AXIS_HAT_Y, MotionEvent.AXIS_Y);
        float strength = Math.max(Math.abs(x), Math.abs(y));
        int previous = sticks.getOrDefault(event.getDeviceId(), 0);
        if (strength < 0.3f) {
            sticks.remove(event.getDeviceId());
        } else if (strength > 0.6f) {
            int next = Math.abs(x) > Math.abs(y)
                    ? (x < 0 ? View.FOCUS_LEFT : View.FOCUS_RIGHT)
                    : (y < 0 ? View.FOCUS_UP : View.FOCUS_DOWN);
            if (next != previous) {
                sticks.put(event.getDeviceId(), next);
                move.accept(next);
            }
        }
    }

    void clearPresses() { pressed.clear(); }

    static boolean isStickMotion(MotionEvent event) {
        return event.getActionMasked() == MotionEvent.ACTION_MOVE
                && event.isFromSource(InputDevice.SOURCE_JOYSTICK);
    }

    static float stick(MotionEvent event, int hat, int stick) {
        float direction = event.getAxisValue(hat);
        return direction != 0 ? direction : event.getAxisValue(stick);
    }

    static boolean eligible(View view) {
        return view != null && view.isShown() && view.isEnabled() && view.isFocusable();
    }

    static void moveAlong(View[] controls, View focused, int direction) {
        int step = direction == View.FOCUS_UP || direction == View.FOCUS_LEFT ? -1 : 1;
        for (int index = 0; index < controls.length; index++) {
            if (controls[index] != focused) continue;
            for (int next = index + step; next >= 0 && next < controls.length; next += step) {
                if (eligible(controls[next]) && controls[next].requestFocus()) return;
            }
            return;
        }
    }

    private static int direction(int button) {
        switch (button) {
            case 1: return View.FOCUS_UP;
            case 2: return View.FOCUS_DOWN;
            case 3: return View.FOCUS_LEFT;
            case 4: return View.FOCUS_RIGHT;
            default: return 0;
        }
    }
}
