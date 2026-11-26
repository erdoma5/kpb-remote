package app.kpb.remote;

import org.junit.Test;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

public class RemoteInputControllerTest {
    private final RemoteInputController input = new RemoteInputController();

    private RemoteInputController.Press press(String token, int key) {
        return input.press(token, key, 1000);
    }

    private RemoteInputController.Release release(String token) {
        return input.release(token, 1100);
    }

    @Test public void physicalR1StartsCaptureImmediately() {
        assertEquals(RemoteInputController.Press.VOICE_NOW, press("key:1/96/10", 10));

        RemoteInputController.Release release = release("key:1/96/10");

        assertTrue(release.endsVoice);
        assertFalse(release.voiceTap);
        assertFalse(release.heldChanged);
    }

    @Test public void axisAndCustomVoiceKeysStartCaptureImmediately() {
        assertEquals(RemoteInputController.Press.VOICE_NOW, press("axis:1/10", 10));
        assertTrue(release("axis:1/10").endsVoice);

        input.setVoiceKey(9);
        assertEquals(RemoteInputController.Press.VOICE_NOW, press("key:2", 9));
    }

    @Test public void shortTapFollowsTheConfiguredVoiceKey() {
        input.setVoiceKey(18);
        input.setVoiceTapEnabled(true);

        assertEquals(RemoteInputController.Press.VOICE_PENDING, press("key:equal", 18));
        assertFalse(input.confirmVoiceHold(1199));
        assertTrue(input.release("key:equal", 1199).voiceTap);
        assertFalse(input.confirmVoiceHold(1200));
        assertEquals(RemoteInputController.Press.HELD_KEY, press("key:r1", 10));
    }

    @Test public void confirmedHoldAndReleaseAtThresholdNeverSendATap() {
        input.setVoiceTapEnabled(true);
        assertEquals(RemoteInputController.Press.VOICE_PENDING, press("axis:1/10", 10));
        assertTrue(input.confirmVoiceHold(1200));
        assertFalse(input.confirmVoiceHold(1201));
        assertFalse(input.release("axis:1/10", 1280).voiceTap);

        press("key:r1", 10);
        RemoteInputController.Release atThreshold = input.release("key:r1", 1200);
        assertTrue(atThreshold.endsVoice);
        assertFalse(atThreshold.voiceTap);
    }

    @Test public void resetAndDuplicateSourcesCannotSendExtraVoiceTaps() {
        input.setVoiceTapEnabled(true);
        press("key:r1", 10);
        assertEquals(RemoteInputController.Press.IGNORED, press("axis:1/10", 10));
        assertFalse(release("key:r1").voiceTap);
        assertTrue(release("axis:1/10").voiceTap);

        press("key:r1", 10);
        input.reset();
        assertFalse(input.confirmVoiceHold(1200));
        assertNull(release("key:r1"));

        input.setVoiceTapEnabled(false);
        assertEquals(RemoteInputController.Press.VOICE_NOW, press("key:r1", 10));
        assertFalse(release("key:r1").voiceTap);
    }

    @Test public void heldKeyProducesPacketAndConfirmedRelease() {
        assertEquals(RemoteInputController.Press.HELD_KEY, press("key:a", 5));
        assertTrue(input.isHeld(5));
        assertArrayEquals(new byte[]{BridgeClient.HELD_KEYS, 5}, input.heldKeysPacket());

        RemoteInputController.Release release = release("key:a");

        assertTrue(release.heldChanged);
        assertFalse(input.isHeld(5));
        assertArrayEquals(new byte[]{BridgeClient.HELD_KEYS}, input.heldKeysPacket());
    }

    @Test public void duplicateTokensOnlyReleaseLogicalKeyOnce() {
        assertEquals(RemoteInputController.Press.HELD_KEY, press("key:first", 5));
        assertEquals(RemoteInputController.Press.IGNORED, press("key:first", 5));
        assertEquals(RemoteInputController.Press.IGNORED, press("key:second", 5));

        RemoteInputController.Release first = release("key:first");
        assertFalse(first.logicalRelease);
        assertFalse(first.heldChanged);
        assertTrue(input.isHeld(5));
        RemoteInputController.Release second = release("key:second");
        assertTrue(second.logicalRelease);
        assertTrue(second.heldChanged);
        assertFalse(input.isHeld(5));
        assertNull(release("key:second"));
    }

    @Test public void axisUsesHysteresis() {
        assertEquals(RemoteInputController.AxisAction.PRESS, input.axis("axis:1/1", 1, 0.8f, true));
        press("axis:1/1", 1);
        assertEquals(RemoteInputController.AxisAction.NONE, input.axis("axis:1/1", 1, 0.5f, true));
        assertEquals(RemoteInputController.AxisAction.RELEASE, input.axis("axis:1/1", 1, 0.2f, true));
        release("axis:1/1");
        assertEquals(RemoteInputController.AxisAction.NONE, input.axis("axis:1/1", 1, 0.2f, true));
    }

    @Test public void resetRequiresNeutralAxisBeforeAnotherPress() {
        assertEquals(RemoteInputController.AxisAction.PRESS, input.axis("axis:1/1", 1, 0.8f, true));
        press("axis:1/1", 1);

        assertTrue(input.reset());
        assertEquals(RemoteInputController.AxisAction.NONE, input.axis("axis:1/1", 1, 0.8f, false));
        assertEquals(RemoteInputController.AxisAction.NONE, input.axis("axis:1/1", 1, 0.8f, true));
        assertEquals(RemoteInputController.AxisAction.NONE, input.axis("axis:1/1", 1, 0.2f, true));
        assertEquals(RemoteInputController.AxisAction.PRESS, input.axis("axis:1/1", 1, 0.8f, true));
    }

    @Test public void repeatedResetKeepsTriggerBlockedUntilItIsReleased() {
        String token = "axis:1/11";
        int trigger = 11;
        press(token, trigger);

        input.reset();
        input.reset();

        assertEquals(RemoteInputController.AxisAction.NONE, input.axis(token, trigger, 0.8f, true));
        assertEquals(RemoteInputController.AxisAction.NONE, input.axis(token, trigger, 0.2f, true));
        assertEquals(RemoteInputController.AxisAction.PRESS, input.axis(token, trigger, 0.8f, true));
    }
}
