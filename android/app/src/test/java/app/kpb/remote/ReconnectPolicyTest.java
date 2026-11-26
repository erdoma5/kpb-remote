package app.kpb.remote;

import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class ReconnectPolicyTest {
    @Test public void retriesUseLinearBackoffAndStopAfterThreeAttempts() {
        ReconnectPolicy policy = new ReconnectPolicy();

        assertTrue(policy.canRetry(true));
        assertEquals(900, policy.nextDelayMillis());
        assertEquals(1800, policy.nextDelayMillis());
        assertEquals(2700, policy.nextDelayMillis());
        assertEquals(3, policy.attempts());
        assertFalse(policy.canRetry(true));
    }

    @Test public void credentialIsRequiredAndSuccessfulConnectionResetsPolicy() {
        ReconnectPolicy policy = new ReconnectPolicy();
        assertFalse(policy.canRetry(false));

        policy.nextDelayMillis();
        assertEquals(1, policy.attempts());
        policy.reset();

        assertEquals(0, policy.attempts());
        assertEquals(900, policy.nextDelayMillis());
    }
}
