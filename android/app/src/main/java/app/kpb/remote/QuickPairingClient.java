package app.kpb.remote;

import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.interfaces.ECPublicKey;
import java.security.spec.ECGenParameterSpec;
import java.security.spec.X509EncodedKeySpec;
import java.util.Arrays;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.TimeUnit;

import javax.crypto.Cipher;
import javax.crypto.KeyAgreement;
import javax.crypto.Mac;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

final class QuickPairingClient {
    static final String BUTTONS = "ABXY";
    static final int CODE_LENGTH = 6;
    static final int PORT = 38388;
    // SubjectPublicKeyInfo header for a 65-byte uncompressed P-256 public key.
    private static final byte[] P256_HEADER = {0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2A, (byte) 0x86,
            0x48, (byte) 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x08, 0x2A, (byte) 0x86, 0x48, (byte) 0xCE,
            0x3D, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00};

    interface Listener {
        void ready(boolean retry);
        void verifying(String sequence);
        void completed(byte[] credential);
        void failed(String message);
    }

    private final Socket socket = new Socket();
    private final ArrayBlockingQueue<String> entries = new ArrayBlockingQueue<>(1);
    private final String host;
    private final Listener listener;
    private volatile boolean cancelled;
    private Thread worker;

    QuickPairingClient(String host, Listener listener) {
        this.host = host;
        this.listener = listener;
    }

    void start() {
        worker = new Thread(this::run, "kpb-pairing");
        worker.start();
    }

    void submit(String sequence) { entries.offer(sequence); }

    void cancel() {
        cancelled = true;
        try { socket.close(); } catch (IOException ignored) { }
        if (worker != null) worker.interrupt();
    }

    private void run() {
        try (Socket connection = socket) {
            KeyPairGenerator generator = KeyPairGenerator.getInstance("EC");
            generator.initialize(new ECGenParameterSpec("secp256r1"));
            KeyPair keys = generator.generateKeyPair();
            byte[] encoded = ((ECPublicKey) keys.getPublic()).getEncoded();
            byte[] clientShare = new byte[97];
            new SecureRandom().nextBytes(clientShare);
            System.arraycopy(encoded, P256_HEADER.length, clientShare, 0, 65);
            byte[] commitment = hash(ascii("KPB pair commitment v1"), clientShare);

            connection.connect(new InetSocketAddress(host, PORT), 3500);
            connection.setSoTimeout(7000);
            DataOutputStream output = new DataOutputStream(connection.getOutputStream());
            DataInputStream input = new DataInputStream(connection.getInputStream());
            output.write(ascii("KPP1"));
            output.write(commitment);
            byte[] macShare = new byte[97];
            input.readFully(macShare);
            output.write(clientShare);

            byte[] remote = Arrays.copyOf(P256_HEADER, P256_HEADER.length + 65);
            System.arraycopy(macShare, 0, remote, P256_HEADER.length, 65);
            KeyAgreement agreement = KeyAgreement.getInstance("ECDH");
            agreement.init(keys.getPrivate());
            agreement.doPhase(KeyFactory.getInstance("EC").generatePublic(new X509EncodedKeySpec(remote)), true);
            byte[] keyMaterial = hkdf(agreement.generateSecret(), hash(commitment, clientShare, macShare));
            SecretKeySpec key = new SecretKeySpec(keyMaterial, 0, 32, "AES");
            String sequences = buttons(keyMaterial);
            String expected = sequences.substring(0, CODE_LENGTH);
            listener.ready(false);
            long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(112);
            while (true) {
                String entered = entries.poll(Math.max(0, deadline - System.nanoTime()), TimeUnit.NANOSECONDS);
                if (entered == null) throw new IOException("配对已过期");
                if (MessageDigest.isEqual(ascii(entered), ascii(expected))) break;
                listener.ready(true);
            }
            listener.verifying(sequences.substring(CODE_LENGTH));
            output.write(crypt(Cipher.ENCRYPT_MODE, key, 0, new byte[]{1}));
            connection.setSoTimeout(120000);
            byte[] sealed = new byte[32];
            input.readFully(sealed);
            byte[] credential = crypt(Cipher.DECRYPT_MODE, key, 1, sealed);
            output.write(crypt(Cipher.ENCRYPT_MODE, key, 2, new byte[]{1}));
            listener.completed(credential);
        } catch (IOException | GeneralSecurityException error) {
            if (!cancelled) listener.failed("未完成配对。请在 Mac 上点「配对掌机」或「重新开始」，再试一次。");
        } catch (InterruptedException stopped) {
            Thread.currentThread().interrupt();
        }
    }

    private static String buttons(byte[] material) {
        StringBuilder code = new StringBuilder(CODE_LENGTH * 2);
        for (int i = 32; i < material.length; i++) {
            for (int shift = 6; shift >= 0; shift -= 2) code.append(BUTTONS.charAt((material[i] >> shift) & 3));
        }
        return code.toString();
    }

    private static byte[] ascii(String value) { return value.getBytes(StandardCharsets.US_ASCII); }

    private static byte[] hash(byte[]... pieces) throws GeneralSecurityException {
        MessageDigest hash = MessageDigest.getInstance("SHA-256");
        for (byte[] piece : pieces) hash.update(piece);
        return hash.digest();
    }

    private static byte[] hkdf(byte[] shared, byte[] salt) throws GeneralSecurityException {
        Mac hmac = Mac.getInstance("HmacSHA256");
        hmac.init(new SecretKeySpec(salt, "HmacSHA256"));
        SecretKeySpec prk = new SecretKeySpec(hmac.doFinal(shared), "HmacSHA256");
        hmac.init(prk);
        hmac.update(ascii("KPB pair v1"));
        byte[] first = hmac.doFinal(new byte[]{1});
        hmac.update(first);
        hmac.update(ascii("KPB pair v1"));
        byte[] second = hmac.doFinal(new byte[]{2});
        byte[] material = Arrays.copyOf(first, 35);
        System.arraycopy(second, 0, material, first.length, 3);
        return material;
    }

    private static byte[] crypt(int mode, SecretKeySpec key, int counter, byte[] packet) throws GeneralSecurityException {
        byte[] nonce = new byte[12];
        nonce[11] = (byte) counter;
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(mode, key, new GCMParameterSpec(128, nonce));
        return cipher.doFinal(packet);
    }
}
