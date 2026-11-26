package app.kpb.remote;

import org.junit.Test;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

import javax.crypto.Cipher;
import javax.crypto.spec.SecretKeySpec;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class BridgeClientTest {
    private final byte[] secret = new byte[16];

    @Test public void consecutiveFramesKeepTheirCiphertextAndSequenceNonce() throws Exception {
        var frameKey = new SecretKeySpec(new byte[32], "AES");
        var sender = new BridgeClient.FrameCipher(Cipher.ENCRYPT_MODE, frameKey);
        var receiver = new BridgeClient.FrameCipher(Cipher.DECRYPT_MODE, frameKey);
        long[] sequences = {0, 1, 0x0102030405060708L};
        byte[][] packets = {{1}, {4, 1, 2, 3, 4}, {9}};
        var bytes = new ByteArrayOutputStream();
        var output = new DataOutputStream(bytes);
        for (int i = 0; i < packets.length; i++) sender.write(output, sequences[i], packets[i]);

        byte[] expected = HexFormat.of().parseHex("00000011cf707dcf80a1b9a61703e795d4d109f0fd"
                + "000000152dc02621f0e003012aabfbc204cee33a0ad1943776"
                + "000000114d99fdf59c7792c42d73bacdfd50968287");
        assertArrayEquals(expected, bytes.toByteArray());

        var input = new DataInputStream(new ByteArrayInputStream(expected));
        for (int i = 0; i < packets.length; i++) assertArrayEquals(packets[i], receiver.read(input, sequences[i]));
    }

    @Test public void silentAuthenticatedSocketTimesOutBeforeFirstPong() throws Exception {
        Listener listener = new Listener();
        try (ServerSocket server = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            BridgeClient client = new BridgeClient(listener, server.getLocalPort(), 400);
            try (Socket peer = connect(client, server)) {
                configure(peer);
                assertTrue(listener.configured.await(2, TimeUnit.SECONDS));
                assertTrue(listener.closed.await(2, TimeUnit.SECONDS));
                assertFalse(client.isReady());
            } finally {
                client.close();
            }
        }
    }

    @Test public void screenRepliesKeepLegacySupportAndRejectLateTaggedAttempts() throws Exception {
        Listener listener = new Listener();
        try (ServerSocket server = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
            BridgeClient client = new BridgeClient(listener, server.getLocalPort(), 3000);
            try (Socket peer = connect(client, server)) {
                BridgeClient.FrameCipher outgoing = configure(peer);
                assertTrue(listener.configured.await(2, TimeUnit.SECONDS));
                assertEquals(1, client.newScreenSession());
                assertEquals(2, client.newScreenSession());
                assertTrue(client.sendScreenRequest(2, BridgeClient.SCREEN_OFFER, new byte[]{42}));
                DataInputStream input = new DataInputStream(peer.getInputStream());
                var incoming = new BridgeClient.FrameCipher(Cipher.DECRYPT_MODE, BridgeClient.key(secret, new byte[16], "c2s"));
                long sequence = 1;
                byte[] packet;
                do { packet = incoming.read(input, sequence++); } while (packet[0] != 28);
                assertArrayEquals(new byte[]{28, 0, 0, 0, 2, 7}, packet);
                assertArrayEquals(new byte[]{7, 42}, incoming.read(input, sequence));

                DataOutputStream output = new DataOutputStream(peer.getOutputStream());
                outgoing.write(output, 1, new byte[]{19, 'L'});
                outgoing.write(output, 2, new byte[]{28, 0, 0, 0, 1, 19, 'A'});
                outgoing.write(output, 3, new byte[]{28, 0, 0, 0, 1, 20, 1});
                outgoing.write(output, 4, new byte[]{28, 0, 0, 0, 1, 22, 6});
                outgoing.write(output, 5, new byte[]{20, 1});
                outgoing.write(output, 6, new byte[]{28, 0, 0, 0, 2, 19, 'B'});
                outgoing.write(output, 7, new byte[]{21, 1});
                assertTrue(listener.drained.await(2, TimeUnit.SECONDS));
                assertEquals(List.of("answer:0:L", "answer:2:B"), listener.acceptedScreenSignals);
            } finally {
                client.close();
            }
        }
    }

    private Socket connect(BridgeClient client, ServerSocket server) throws Exception {
        server.setSoTimeout(2000);
        client.connect(InetAddress.getLoopbackAddress().getHostAddress(), secret);
        Socket peer = server.accept();
        peer.setSoTimeout(2000);
        return peer;
    }

    private BridgeClient.FrameCipher configure(Socket peer) throws Exception {
        DataOutputStream output = new DataOutputStream(peer.getOutputStream());
        byte[] challenge = new byte[16];
        output.writeBytes("KPB1");
        output.write(challenge);
        output.flush();
        var incoming = new BridgeClient.FrameCipher(Cipher.DECRYPT_MODE, BridgeClient.key(secret, challenge, "c2s"));
        assertArrayEquals(new byte[]{1}, incoming.read(new DataInputStream(peer.getInputStream()), 0));
        var outgoing = new BridgeClient.FrameCipher(Cipher.ENCRYPT_MODE, BridgeClient.key(secret, challenge, "s2c"));
        outgoing.write(output, 0, new byte[]{17, 10});
        return outgoing;
    }

    private static final class Listener implements BridgeClient.Listener {
        final CountDownLatch configured = new CountDownLatch(1);
        final CountDownLatch closed = new CountDownLatch(1);
        final CountDownLatch drained = new CountDownLatch(1);
        final List<String> acceptedScreenSignals = new ArrayList<>();

        @Override public void configured(BridgeClient source, int voiceKey) { configured.countDown(); }
        @Override public void closed(BridgeClient source, String message) { closed.countDown(); }
        @Override public void status(BridgeClient source, int kind, String message) {}
        @Override public void actionFeedback(BridgeClient source, int phase, String title, String keys) {}
        @Override public void deviceAction(BridgeClient source, int action, String details) { drained.countDown(); }
        @Override public void screenAnswer(BridgeClient source, int id, String sdp) {
            accept(id, "answer:" + id + ":" + sdp);
        }
        @Override public void screenStatus(BridgeClient source, int id, BridgeClient.ScreenStatus status, String message) {
            accept(id, "status:" + id);
        }
        @Override public void screenViewport(BridgeClient source, int id, byte[] message) {
            accept(id, "viewport:" + id);
        }
        private void accept(int id, String description) {
            if (BridgeClient.matchesScreenSession(2, id)) acceptedScreenSignals.add(description);
        }
    }
}
