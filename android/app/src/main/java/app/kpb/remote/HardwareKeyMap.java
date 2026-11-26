package app.kpb.remote;

import android.view.KeyEvent;

final class HardwareKeyMap {
    private HardwareKeyMap() { }

    static int defaultKey(int keyCode, int scanCode, boolean fromGamepad) {
        if (scanCode == 753) return 18;
        switch (keyCode) {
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
            case KeyEvent.KEYCODE_BACK: return fromGamepad ? 17 : 0;
            case KeyEvent.KEYCODE_EQUALS: return fromGamepad ? 18 : 0;
            default: return 0;
        }
    }
}
