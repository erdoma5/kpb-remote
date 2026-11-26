package app.kpb.remote;

import android.annotation.SuppressLint;
import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.os.Process;
import android.os.SystemClock;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;
import java.util.List;
import java.util.function.BiConsumer;

final class MicrophoneCapture {
    interface PacketSink {
        boolean send(byte... packet);
    }

    private static final int SAMPLE_RATE = 16_000;
    private static final int SAMPLES_PER_FRAME = 320;
    private static final int MAX_BUFFERED_FRAMES = 16;
    private final PacketSink packets;
    private final int key;
    private final BiConsumer<Boolean, String> completed;
    private volatile boolean holding = true;
    private volatile boolean cancelled;
    private volatile boolean committed;
    private boolean began;

    MicrophoneCapture(PacketSink packets, int key, boolean committed, BiConsumer<Boolean, String> completed) {
        this.packets = packets;
        this.key = key;
        this.committed = committed;
        this.completed = completed;
    }

    void start() {
        new Thread(this::record, "kpb-microphone").start();
    }

    synchronized void commit() {
        if (committed || cancelled || !holding) return;
        // Queue the start before the UI thread can enqueue a following tap.
        began = packets.send(BridgeClient.VOICE_START, (byte) key);
        committed = true;
    }

    synchronized void stop(boolean cancel) {
        if (cancel) {
            if (!cancelled && began) packets.send(BridgeClient.VOICE_CANCEL);
            cancelled = true;
        } else if (holding && began) {
            packets.send(BridgeClient.VOICE_RELEASED);
        }
        holding = false;
    }

    private synchronized boolean beginVoice() {
        if (!began && holding && !cancelled) began = packets.send(BridgeClient.VOICE_START, (byte) key);
        return began;
    }

    @SuppressLint("MissingPermission") // MainActivity verifies RECORD_AUDIO before starting a session.
    private void record() {
        Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO);
        AudioRecord microphone = null;
        boolean sending = false;
        String error = null;
        try {
            int minimum = AudioRecord.getMinBufferSize(SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
            if (minimum <= 0) throw new IllegalStateException("KPB 麦克风不支持 16 kHz 录音");
            microphone = new AudioRecord(MediaRecorder.AudioSource.MIC, SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT, Math.max(minimum, SAMPLES_PER_FRAME * 8));
            if (microphone.getState() != AudioRecord.STATE_INITIALIZED) throw new IllegalStateException("无法打开 KPB 麦克风");
            if (!holding) return;
            microphone.startRecording();
            if (microphone.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING) {
                throw new IllegalStateException("无法开始录音");
            }
            short[] samples = new short[SAMPLES_PER_FRAME];
            List<byte[]> buffered = new ArrayList<>();
            long deadline = SystemClock.elapsedRealtime() + 90_000;
            while (!cancelled && SystemClock.elapsedRealtime() < deadline) {
                if (committed && !sending) {
                    sending = beginVoice();
                    if (!sending || !sendBuffered(buffered)) break;
                    buffered.clear();
                }
                if (!holding) break;
                int count = microphone.read(samples, 0, samples.length, AudioRecord.READ_BLOCKING);
                if (count < 0) throw new IllegalStateException("读取 KPB 麦克风失败");
                if (cancelled || count == 0) continue;
                ByteBuffer frame = ByteBuffer.allocate(1 + count * 2).order(ByteOrder.LITTLE_ENDIAN);
                frame.put(BridgeClient.AUDIO);
                for (int index = 0; index < count; index++) frame.putShort(samples[index]);
                if (sending) {
                    if (!packets.send(frame.array())) break;
                } else if (buffered.size() < MAX_BUFFERED_FRAMES) {
                    buffered.add(frame.array());
                }
            }
        } catch (RuntimeException failure) {
            error = failure instanceof SecurityException ? "请授权 KPB 麦克风" : failure.getMessage();
        } finally {
            finish(microphone, error, sending);
        }
    }

    private void finish(AudioRecord microphone, String error, boolean sending) {
        boolean started;
        synchronized (this) {
            holding = false;
            started = began;
            if (started && !cancelled) {
                cancelled = error != null || !sending;
                packets.send(cancelled ? BridgeClient.VOICE_CANCEL : BridgeClient.VOICE_STOP);
            }
        }
        if (microphone != null) {
            if (microphone.getRecordingState() == AudioRecord.RECORDSTATE_RECORDING) microphone.stop();
            microphone.release();
        }
        completed.accept(started && sending, error);
    }

    private boolean sendBuffered(List<byte[]> buffered) {
        for (byte[] frame : buffered) {
            if (cancelled || !packets.send(frame)) return false;
        }
        return true;
    }
}
