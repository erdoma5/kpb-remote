package app.kpb.remote;

import android.view.KeyEvent;

import org.junit.Test;

import static org.junit.Assert.assertEquals;

public class HardwareKeyMapTest {
    @Test public void mapsNativeDpadAndFaceButtons() {
        assertEquals(1, HardwareKeyMap.defaultKey(KeyEvent.KEYCODE_DPAD_UP, 0, true));
        assertEquals(4, HardwareKeyMap.defaultKey(KeyEvent.KEYCODE_DPAD_RIGHT, 0, true));
        assertEquals(5, HardwareKeyMap.defaultKey(KeyEvent.KEYCODE_BUTTON_A, 0, true));
        assertEquals(8, HardwareKeyMap.defaultKey(KeyEvent.KEYCODE_BUTTON_Y, 0, true));
        assertEquals(10, HardwareKeyMap.defaultKey(KeyEvent.KEYCODE_BUTTON_R1, 0, true));
    }

    @Test public void backAndEqualsAreOnlyMappedForGamepads() {
        assertEquals(17, HardwareKeyMap.defaultKey(KeyEvent.KEYCODE_BACK, 0, true));
        assertEquals(18, HardwareKeyMap.defaultKey(KeyEvent.KEYCODE_EQUALS, 0, true));
        assertEquals(0, HardwareKeyMap.defaultKey(KeyEvent.KEYCODE_BACK, 0, false));
        assertEquals(0, HardwareKeyMap.defaultKey(KeyEvent.KEYCODE_EQUALS, 0, false));
    }

    @Test public void gpioEqualScanCodeMapsToLogicalEqual() {
        assertEquals(18, HardwareKeyMap.defaultKey(0, 753, false));
    }

    @Test public void unknownKeysRemainUnmapped() {
        assertEquals(0, HardwareKeyMap.defaultKey(KeyEvent.KEYCODE_VOLUME_UP, 0, true));
    }
}
