package app.kpb.remote;

import org.junit.Test;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

public class PairingCredentialTest {
    @Test public void parsesFormattedHexAndRoundTripsToLowerCase() {
        byte[] expected = new byte[]{0, 1, 15, 16, 31, 32, 63, 64, 127, -128, -1, -2, 90, -91, 52, -52};

        byte[] parsed = PairingCredential.parse("00 01-0F10 1F20-3F40 7F80-FFFE 5AA5-34CC");

        assertArrayEquals(expected, parsed);
        assertEquals("00010f101f203f407f80fffe5aa534cc", PairingCredential.hex(parsed));
        assertArrayEquals(parsed, PairingCredential.parse(PairingCredential.hex(parsed)));
    }

    @Test public void rejectsInvalidCredentials() {
        assertNull(PairingCredential.parse(""));
        assertNull(PairingCredential.parse("0011"));
        assertNull(PairingCredential.parse("gg0010f101f203f407f80fffe5aa534cc"));
        assertNull(PairingCredential.parse("00010f101f203f407f80fffe5aa534cc00"));
    }
}
