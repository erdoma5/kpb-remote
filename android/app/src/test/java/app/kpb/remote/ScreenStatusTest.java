package app.kpb.remote;

import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class ScreenStatusTest {
    @Test public void detailedFailureCanRetryOnlyBeforeTheFirstFrame() {
        BridgeClient.ScreenStatus status = BridgeClient.ScreenStatus.fromWire((byte) 2);

        assertTrue(status.appliesTo(true));
        assertTrue(status.shouldRetryInCompatibilityMode(false));
        assertFalse(status.shouldRetryInCompatibilityMode(true));
    }

    @Test public void compatibilityAttemptIgnoresLateDetailedFailure() {
        BridgeClient.ScreenStatus status = BridgeClient.ScreenStatus.fromWire((byte) 2);

        assertFalse(status.appliesTo(false));
    }

    @Test public void terminalFailureNeverRequestsCompatibilityMode() {
        BridgeClient.ScreenStatus status = BridgeClient.ScreenStatus.fromWire((byte) 1);

        assertEquals(BridgeClient.ScreenStatus.ENDED, status);
        assertTrue(status.appliesTo(false));
        assertTrue(status.appliesTo(true));
        assertFalse(status.shouldRetryInCompatibilityMode(false));
    }
}
