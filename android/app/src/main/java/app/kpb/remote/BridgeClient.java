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
    private static final byte ACTION_FEEDBACK = 26;
    static final byte KEY_PREVIEW_STATE = 27;
    static final byte SCREEN_SESSION = 28;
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
    static final int KEY_PREVIEW_CONFIGURATION = 6;
    private static final int MAX_FRAME = 64 * 1024;
    private static final int READ_TIMEOUT_MILLIS = 11_000;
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
        void screenAnswer(BridgeClient source, int sessionId, String sdp);
        void screenStatus(BridgeClient source, int sessionId, ScreenStatus status, String message);
        void deviceAction(BridgeClient source, int action, String details);
        void screenViewport(BridgeClient source, int sessionId, byte[] message);
        void closed(BridgeClient source, String message);
    }

    private final Socket socket = new Socket();
    private final ArrayBlockingQueue<byte[]> queue = new ArrayBlockingQueue<>(96);
    private final Listener listener;
    private final int port;
    private final int readTimeoutMillis;
    private volatile Thread writer;
    private volatile boolean ready;
    private String address;
    private int nextScreenSession;
    private boolean taggedScreenReplies;

    BridgeClient(Listener listener) {
        this(listener, PORT, READ_TIMEOUT_MILLIS);
    }

    BridgeClient(Listener listener, int port, int readTimeoutMillis) {
        this.listener = listener;
        this.port = port;
        this.readTimeoutMillis = readTimeoutMillis;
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

    int newScreenSession() {
        if (++nextScreenSession == 0) ++nextScreenSession;
        return nextScreenSession;
    }

    // Keep the original request for older Macs. New Macs use the preceding
    // tag to scope the response and ignore a stop for a previous attempt.
    boolean sendScreenRequest(int sessionId, byte type, byte[] payload) {
        byte[] request = ByteBuffer.allocate(1 + payload.length).put(type).put(payload).array();
        return send(ByteBuffer.allocate(6).put(SCREEN_SESSION).putInt(sessionId).put(type).array()) &&
                send(request);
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
            socket.connect(new InetSocketAddress(address, port), 4500);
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
            FrameCipher outgoing = new FrameCipher(Cipher.ENCRYPT_MODE, key(secret, challenge, "c2s"));
            FrameCipher incoming = new FrameCipher(Cipher.DECRYPT_MODE, key(secret, challenge, "s2c"));
            outgoing.write(output, 0, new byte[]{1});
            byte[] configuration = incoming.read(input, 0);
            if (configuration.length != 2 || configuration[0] != CONFIGURATION) {
                throw new IOException("Mac 未确认配对");
            }
            socket.setSoTimeout(readTimeoutMillis);
            // Announce confirmed releases before any input can enter the writer queue.
            queue.add(new byte[]{KEY_RELEASE});
            queue.add(new byte[]{VIEWPORT_SUPPORTED});
            queue.add(new byte[]{KEY_PREVIEW_STATE});
            ready = true;
            writer = new Thread(() -> sendQueued(output, outgoing), "kpb-send");
            writer.start();
            listener.configured(this, Byte.toUnsignedInt(configuration[1]));
            long sequence = 1;
            while (isReady()) {
                byte[] message = incoming.read(input, sequence++);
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
                } else if (message[0] == DEVICE_ACTION && message.length >= 2) {
                    listener.deviceAction(this, Byte.toUnsignedInt(message[1]),
                            new String(message, 2, message.length - 2, StandardCharsets.UTF_8));
                } else if (message[0] == SCREEN_SESSION && message.length >= 7) {
                    int sessionId = ByteBuffer.wrap(message, 1, 4).getInt();
                    if (sessionId != 0 && receiveScreenSignal(sessionId, Arrays.copyOfRange(message, 5, message.length))) {
                        taggedScreenReplies = true;
                    }
                } else if (!taggedScreenReplies) {
                    // Old peers have no session ID. PONG and unknown packets fall through here.
                    receiveScreenSignal(0, message);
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

    private boolean receiveScreenSignal(int sessionId, byte[] message) {
        if (message.length < 2) return false;
        if (message[0] == SCREEN_ANSWER) {
            listener.screenAnswer(this, sessionId, new String(message, 1, message.length - 1, StandardCharsets.UTF_8));
        } else if (message[0] == SCREEN_STATUS) {
            listener.screenStatus(this, sessionId, ScreenStatus.fromWire(message[1]),
                    new String(message, 2, message.length - 2, StandardCharsets.UTF_8));
        } else if (message[0] == SCREEN_VIEWPORT) {
            listener.screenViewport(this, sessionId, message);
        } else {
            return false;
        }
        return true;
    }

    static boolean matchesScreenSession(int activeSession, int incomingSession) {
        return incomingSession == 0 || activeSession == incomingSession;
    }

    private void sendQueued(DataOutputStream output, FrameCipher outgoing) {
        long sequence = 1;
        long nextPing = System.nanoTime();
        try {
            while (isReady()) {
                long wait = nextPing - System.nanoTime();
                if (wait <= 0) {
                    outgoing.write(output, sequence++, new byte[]{PING});
                    nextPing = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
                } else {
                    byte[] packet = queue.poll(wait, TimeUnit.NANOSECONDS);
                    if (packet != null) outgoing.write(output, sequence++, packet);
                }
            }
        } catch (InterruptedException stopped) {
            Thread.currentThread().interrupt();
        } catch (IOException | GeneralSecurityException error) {
            close();
        }
    }

    static SecretKeySpec key(byte[] secret, byte[] challenge, String direction) throws GeneralSecurityException {
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(secret, "HmacSHA256"));
        mac.update(MAGIC);
        mac.update(challenge);
        return new SecretKeySpec(mac.doFinal(direction.getBytes(StandardCharsets.US_ASCII)), "AES");
    }

    // Each direction owns a cipher for this connection. Every record still uses its own sequence nonce.
    static final class FrameCipher {
        private final Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        private final ByteBuffer nonce = ByteBuffer.allocate(12);
        private final int mode;
        private final SecretKeySpec key;

        FrameCipher(int mode, SecretKeySpec key) throws GeneralSecurityException {
            this.mode = mode;
            this.key = key;
        }

        byte[] read(DataInputStream input, long counter) throws IOException, GeneralSecurityException {
            int size = input.readInt();
            if (size < 17 || size > MAX_FRAME) throw new IOException("网络消息长度无效");
            byte[] bytes = new byte[size];
            input.readFully(bytes);
            return crypt(counter, bytes);
        }

        void write(DataOutputStream output, long counter, byte[] plaintext) throws IOException, GeneralSecurityException {
            byte[] sealed = crypt(counter, plaintext);
            output.writeInt(sealed.length);
            output.write(sealed);
            output.flush();
        }

        private byte[] crypt(long counter, byte[] input) throws GeneralSecurityException {
            nonce.putLong(4, counter);
            cipher.init(mode, key, new GCMParameterSpec(128, nonce.array()));
            return cipher.doFinal(input);
        }
    }

    static byte[] parseCode(String code) {
        return PairingCredential.parse(code);
    }
}
