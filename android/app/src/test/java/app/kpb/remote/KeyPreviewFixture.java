package app.kpb.remote;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.HexFormat;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;

/** Loopback peer driven by scripts/smoke-key-preview.sh. */
public final class KeyPreviewFixture implements BridgeClient.Listener {
    private final KeyPreviewInput preview = new KeyPreviewInput();
    private final LinkedBlockingQueue<Integer> subscriptions = new LinkedBlockingQueue<>();
    private final LinkedBlockingQueue<Integer> screenReplies = new LinkedBlockingQueue<>();
    private final BridgeClient bridge;
    private byte[] lastPressed;

    private KeyPreviewFixture(int port) {
        bridge = new BridgeClient(this, port, 11_000);
    }

    public static void main(String[] args) throws Exception {
        KeyPreviewFixture fixture = new KeyPreviewFixture(Integer.parseInt(args[0]));
        fixture.bridge.connect("127.0.0.1", HexFormat.of().parseHex(args[1]));
        try (BufferedReader input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.US_ASCII))) {
            for (String line; (line = input.readLine()) != null;) fixture.command(line);
        } finally {
            fixture.bridge.close();
        }
    }

    private void command(String line) throws Exception {
        if (line.startsWith("subscription ")) {
            assertNext(subscriptions, Integer.parseInt(line.substring(13)), "preview subscription");
        } else if (line.equals("offer")) {
            int id = bridge.newScreenSession();
            check(bridge.sendScreenRequest(id, BridgeClient.SCREEN_OFFER, new byte[]{'v'}));
            assertNext(screenReplies, id, "tagged screen response");
        } else if (line.equals("stale")) {
            check(lastPressed != null && bridge.send(lastPressed));
        } else {
            synchronized (preview) {
                if (line.equals("hidden")) {
                    check(!preview.axis("left-trigger", 11, 1) && preview.packet() == null);
                    return;
                }
                boolean left = line.startsWith("L2");
                boolean down = line.endsWith("+");
                check(preview.axis(left ? "left-trigger" : "right-trigger", left ? 11 : 12, down ? 1 : 0));
                byte[] packet = preview.packet();
                check(packet != null && bridge.send(packet));
                if (down) lastPressed = packet;
            }
        }
    }

    private static void assertNext(LinkedBlockingQueue<Integer> queue, int expected, String description) throws Exception {
        Integer actual = queue.poll(5, TimeUnit.SECONDS);
        if (actual == null || actual != expected) {
            throw new AssertionError(description + ": expected " + expected + ", got " + actual);
        }
    }

    private static void check(boolean success) {
        if (!success) throw new AssertionError("Key preview fixture could not complete a command");
    }

    @Override public void deviceAction(BridgeClient source, int action, String details) {
        if (action != BridgeClient.KEY_PREVIEW_CONFIGURATION) return;
        int id = Integer.parseInt(details);
        synchronized (preview) {
            if (preview.setSubscription(id) && id != 0) check(bridge.send(preview.packet()));
        }
        subscriptions.add(id);
    }

    @Override public void configured(BridgeClient source, int voiceKey) {}
    @Override public void closed(BridgeClient source, String message) {}
    @Override public void status(BridgeClient source, int kind, String message) {}
    @Override public void actionFeedback(BridgeClient source, int phase, String title, String keys) {}
    @Override public void screenAnswer(BridgeClient source, int id, String sdp) {}
    @Override public void screenStatus(BridgeClient source, int id, BridgeClient.ScreenStatus status, String message) {
        if (status == BridgeClient.ScreenStatus.ENDED) screenReplies.add(id);
    }
    @Override public void screenViewport(BridgeClient source, int id, byte[] message) {}
}
