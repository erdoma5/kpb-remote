package app.kpb.remote;

import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.util.Arrays;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.TimeUnit;

import javax.crypto.Cipher;
import javax.crypto.Mac;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

final class BridgeClient {
    static final int PORT = 38387;
    static final byte KEY_TAP = 2;
    static final byte VOICE_START = 3;
    static final byte AUDIO = 4;
    static final byte VOICE_STOP = 5;
    static final byte VOICE_CANCEL = 6;
    static final byte SCREEN_OFFER = 7;
    static final byte SCREEN_STOP = 8;
    static final byte HELD_KEYS = 9;
    static final byte KEY_RELEASE = 10;
    private static final byte VIEWPORT_SUPPORTED = 11;
    private static final byte TOUCH_CLICK = 12;
    private static final byte PING = 13;
    private static final byte VIEWPORT_ZOOM = 14;
    static final byte VOICE_RELEASED = 15;
    static final byte VOICE_KEY_DOWN = 16;
    static final int STOP_CAPTURE = 1;
    static final int VOICE_FINISHED = 2;
    static final int INPUT_PAUSED = 3;
    private static final byte CONFIGURATION = 17;
    private static final byte STATUS = 18;
    private static final byte SCREEN_ANSWER = 19;
    private static final byte SCREEN_STATUS = 20;
    private static final byte DEVICE_ACTION = 21;
    private static final byte SCREEN_VIEWPORT = 22;
    private static final byte PONG = 23;
    private static final byte ACTION_FEEDBACK = 26;
    static final int ACTION_PULSE = 0;
    static final int ACTION_HELD = 1;
    static final int ACTION_ENDED = 2;
    static final byte VOICE_KEY_TAP = 24;
    static final byte VIDEO_DETAIL = 25;
    static final int VIEWPORT_RESET = 1;
    static final int VIEWPORT_CONTENT = 2;
    static final int VIEWPORT_POINTER = 3;
    static final int VIEWPORT_HIDDEN = 4;
    static final int VIEWPORT_TOUCH_TARGET = 5;
    static final int VIEWPORT_SWITCHING = 6;
    static final int VIEWPORT_SOURCE_INFO = 7;
    static final int KEY_GUIDE = 1;
    static final int STREAM_CONTROLS = 2;
    static final int START_MENU_CONFIGURATION = 3;
    static final int EQUAL_KEY_SETUP = 4;
    static final int VOICE_TAP_CONFIGURATION = 5;
    private static final int MAX_FRAME = 64 * 1024;
    private static final byte[] MAGIC = "KPB1".getBytes(StandardCharsets.US_ASCII);

    enum ScreenStatus {
        INFO, ENDED, DETAIL_FAILED;

        static ScreenStatus fromWire(byte value) {
            return switch (value) {
                case 0 -> INFO;
                case 2 -> DETAIL_FAILED;
                default -> ENDED;
            };
        }

        boolean appliesTo(boolean requestedDetail) {
            return this != DETAIL_FAILED || requestedDetail;
        }

        boolean shouldRetryInCompatibilityMode(boolean presentedFrame) {
            return this == DETAIL_FAILED && !presentedFrame;
        }
    }

    interface Listener {
        void configured(BridgeClient source, int voiceKey);
        void status(BridgeClient source, int kind, String message);
        void actionFeedback(BridgeClient source, int phase, String title, String keys);
        void screenAnswer(BridgeClient source, String sdp);
        void screenStatus(BridgeClient source, ScreenStatus status, String message);
        void deviceAction(BridgeClient source, int action, String details);
        void screenViewport(BridgeClient source, byte[] message);
        void closed(BridgeClient source, String message);
    }

    private final Socket socket = new Socket();
    private final ArrayBlockingQueue<byte[]> queue = new ArrayBlockingQueue<>(96);
    private final Listener listener;
    private volatile Thread writer;
    private volatile boolean ready;
    private String address;

    BridgeClient(Listener listener) {
        this.listener = listener;
    }

    void connect(String address, byte[] secret) {
        this.address = address;
        new Thread(() -> run(address, secret), "kpb-connection").start();
    }

    String connectedAddress() { return address; }

    boolean isReady() {
        return ready && !socket.isClosed();
    }

    boolean send(byte... message) {
        if (!isReady() || message.length + 16 > MAX_FRAME) return false;
        if (queue.offer(message)) return true;
        close();
        return false;
    }

    boolean sendTouchClick(int token, float x, float y) {
        return send(ByteBuffer.allocate(9).put(TOUCH_CLICK).putInt(token)
                .putShort((short) Math.round(x * 65535f))
                .putShort((short) Math.round(y * 65535f)).array());
    }

    void sendViewportZoom(float zoom) {
        int value = Math.round(zoom * 256f);
        send(VIEWPORT_ZOOM, (byte) (value >> 8), (byte) value);
    }

    void close() {
        ready = false;
        try { socket.close(); } catch (IOException ignored) { }
        Thread thread = writer;
        if (thread != null) thread.interrupt();
        queue.clear();
    }

    private void run(String address, byte[] secret) {
        String closedMessage = "连接已断开";
        try {
            socket.connect(new InetSocketAddress(address, PORT), 4500);
            socket.setTcpNoDelay(true);
            socket.setKeepAlive(true);
            socket.setSoTimeout(6000);
            DataInputStream input = new DataInputStream(new BufferedInputStream(socket.getInputStream()));
            DataOutputStream output = new DataOutputStream(new BufferedOutputStream(socket.getOutputStream()));
            byte[] magic = new byte[MAGIC.length];
            byte[] challenge = new byte[16];
            input.readFully(magic);
            if (!Arrays.equals(magic, MAGIC)) throw new IOException("Mac 端协议版本不匹配");
            input.readFully(challenge);
            SecretKeySpec outgoing = key(secret, challenge, "c2s");
            SecretKeySpec incoming = key(secret, challenge, "s2c");
            write(output, outgoing, 0, new byte[]{1});
            byte[] configuration = read(input, incoming, 0);
            if (configuration.length != 2 || configuration[0] != CONFIGURATION) {
                throw new IOException("Mac 未确认配对");
            }
            socket.setSoTimeout(0);
            // Announce confirmed releases before any input can enter the writer queue.
            queue.add(new byte[]{KEY_RELEASE});
            queue.add(new byte[]{VIEWPORT_SUPPORTED});
            ready = true;
            writer = new Thread(() -> sendQueued(output, outgoing), "kpb-send");
            writer.start();
            listener.configured(this, Byte.toUnsignedInt(configuration[1]));
            long sequence = 1;
            while (isReady()) {
                byte[] message = read(input, incoming, sequence++);
                if (message[0] == CONFIGURATION && message.length == 2) {
                    listener.configured(this, Byte.toUnsignedInt(message[1]));
                } else if (message[0] == STATUS && message.length >= 2) {
                    listener.status(this, Byte.toUnsignedInt(message[1]), new String(message, 2, message.length - 2, StandardCharsets.UTF_8));
                } else if (message[0] == ACTION_FEEDBACK && message.length >= 2) {
                    int phase = Byte.toUnsignedInt(message[1]);
                    String text = new String(message, 2, message.length - 2, StandardCharsets.UTF_8);
                    int separator = text.indexOf('\n');
                    listener.actionFeedback(this, phase, separator < 0 ? text : text.substring(0, separator),
                            separator < 0 ? "" : text.substring(separator + 1));
                } else if (message[0] == SCREEN_ANSWER && message.length >= 2) {
                    listener.screenAnswer(this, new String(message, 1, message.length - 1, StandardCharsets.UTF_8));
                } else if (message[0] == SCREEN_STATUS && message.length >= 2) {
                    listener.screenStatus(this, ScreenStatus.fromWire(message[1]),
                            new String(message, 2, message.length - 2, StandardCharsets.UTF_8));
                } else if (message[0] == DEVICE_ACTION && message.length >= 2) {
                    listener.deviceAction(this, Byte.toUnsignedInt(message[1]),
                            new String(message, 2, message.length - 2, StandardCharsets.UTF_8));
                } else if (message[0] == PONG && message.length == 1) {
                    socket.setSoTimeout(11_000);
                } else if (message[0] == SCREEN_VIEWPORT) {
                    listener.screenViewport(this, message);
                }
            }
        } catch (IOException | GeneralSecurityException error) {
            if (!isReady() && !socket.isClosed()) {
                closedMessage = "连接失败，请检查 Mac 地址、配对码和局域网权限";
            }
        } finally {
            close();
            listener.closed(this, closedMessage);
        }
    }

    private void sendQueued(DataOutputStream output, SecretKeySpec key) {
        long sequence = 1;
        long nextPing = System.nanoTime();
        try {
            while (isReady()) {
                long wait = nextPing - System.nanoTime();
                if (wait <= 0) {
                    write(output, key, sequence++, new byte[]{PING});
                    nextPing = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
                } else {
                    byte[] packet = queue.poll(wait, TimeUnit.NANOSECONDS);
                    if (packet != null) write(output, key, sequence++, packet);
                }
            }
        } catch (InterruptedException stopped) {
            Thread.currentThread().interrupt();
        } catch (IOException | GeneralSecurityException error) {
            close();
        }
    }

    private static SecretKeySpec key(byte[] secret, byte[] challenge, String direction) throws GeneralSecurityException {
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(secret, "HmacSHA256"));
        mac.update(MAGIC);
        mac.update(challenge);
        return new SecretKeySpec(mac.doFinal(direction.getBytes(StandardCharsets.US_ASCII)), "AES");
    }

    private static byte[] read(DataInputStream input, SecretKeySpec key, long counter) throws IOException, GeneralSecurityException {
        int size = input.readInt();
        if (size < 17 || size > MAX_FRAME) throw new IOException("网络消息长度无效");
        byte[] bytes = new byte[size];
        input.readFully(bytes);
        return crypt(Cipher.DECRYPT_MODE, key, counter, bytes);
    }

    private static void write(DataOutputStream output, SecretKeySpec key, long counter, byte[] plaintext) throws IOException, GeneralSecurityException {
        byte[] sealed = crypt(Cipher.ENCRYPT_MODE, key, counter, plaintext);
        output.writeInt(sealed.length);
        output.write(sealed);
        output.flush();
    }

    private static byte[] crypt(int mode, SecretKeySpec key, long counter, byte[] input) throws GeneralSecurityException {
        byte[] nonce = ByteBuffer.allocate(12).putInt(0).putLong(counter).array();
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(mode, key, new GCMParameterSpec(128, nonce));
        return cipher.doFinal(input);
    }

    static byte[] parseCode(String code) {
        return PairingCredential.parse(code);
    }
}
