package app.kpb.remote;

import org.junit.Test;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

public class KeyPreviewInputTest {
    @Test public void triggersRemainVisibleWhileDesktopControlResets() {
        KeyPreviewInput preview = new KeyPreviewInput();
        RemoteInputController desktop = new RemoteInputController();
        preview.setSubscription(7);

        assertTrue(preview.axis("axis:1/11", 11, 0.8f));
        assertTrue(preview.axis("axis:1/12", 12, 0.8f));
        desktop.press("axis:1/11", 11, 1000);
        desktop.press("axis:1/12", 12, 1010);
        desktop.reset();
        assertFalse(desktop.isHeld(11));
        assertFalse(desktop.isHeld(12));
        assertArrayEquals(new byte[]{BridgeClient.KEY_PREVIEW_STATE, 7, 11, 12}, preview.packet());

        assertFalse(preview.axis("axis:1/11", 11, 0.5f));
        assertTrue(preview.axis("axis:1/11", 11, 0.2f));
        assertTrue(preview.axis("axis:1/12", 12, 0.2f));
        assertArrayEquals(new byte[]{BridgeClient.KEY_PREVIEW_STATE, 7}, preview.packet());
    }

    @Test public void previewCoalescesKeyAndAxisSourcesAndClearsOnFocusLoss() {
        KeyPreviewInput preview = new KeyPreviewInput();
        preview.setSubscription(9);
        assertTrue(preview.press("key:l2", 11));
        assertFalse(preview.axis("axis:1/11", 11, 0.8f));
        assertFalse(preview.release("key:l2"));
        assertArrayEquals(new byte[]{BridgeClient.KEY_PREVIEW_STATE, 9, 11}, preview.packet());

        assertTrue(preview.clear());
        assertArrayEquals(new byte[]{BridgeClient.KEY_PREVIEW_STATE, 9}, preview.packet());
    }

    @Test public void previewIsInactiveOutsideItsSubscription() {
        KeyPreviewInput preview = new KeyPreviewInput();
        assertFalse(preview.press("key:r2", 12));
        assertNull(preview.packet());
        assertTrue(preview.setSubscription(255));
        assertTrue(preview.press("key:r2", 12));
        assertFalse(preview.setSubscription(255));
        assertFalse(preview.setSubscription(256));
        assertArrayEquals(new byte[]{BridgeClient.KEY_PREVIEW_STATE, (byte)255, 12}, preview.packet());
        assertTrue(preview.setSubscription(0));
        assertNull(preview.packet());
        assertFalse(preview.release("key:r2"));
    }
}
