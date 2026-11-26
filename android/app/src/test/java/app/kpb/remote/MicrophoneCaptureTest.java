package app.kpb.remote;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

public class MicrophoneCaptureTest {
    private final List<byte[]> packets = new ArrayList<>();
    private final MicrophoneCapture capture = new MicrophoneCapture(packets::add, 18, false, (started, error) -> {});

    @Test public void discardingAShortVoicePressDoesNotStartASession() {
        capture.stop(true);
        capture.commit();

        assertTrue(packets.isEmpty());
    }

    @Test public void committingAHoldOrdersStartBeforeReleaseAndCancellation() {
        capture.commit();
        capture.commit();
        capture.stop(false);
        capture.stop(true);
        capture.stop(true);

        assertEquals(3, packets.size());
        assertArrayEquals(new byte[]{BridgeClient.VOICE_START, 18}, packets.get(0));
        assertArrayEquals(new byte[]{BridgeClient.VOICE_RELEASED}, packets.get(1));
        assertArrayEquals(new byte[]{BridgeClient.VOICE_CANCEL}, packets.get(2));
    }
}
