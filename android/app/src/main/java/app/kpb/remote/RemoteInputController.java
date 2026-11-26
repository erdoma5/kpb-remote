package app.kpb.remote;

import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

final class RemoteInputController {
    static final int DEFAULT_VOICE_KEY = 10;
    static final long VOICE_HOLD_MILLIS = 200;
    static final float AXIS_RELEASE_THRESHOLD = 0.3f;
    static final float AXIS_PRESS_THRESHOLD = 0.6f;

    enum Press {
        IGNORED,
        VOICE_NOW,
        VOICE_PENDING,
        HELD_KEY
    }

    enum AxisAction {
        NONE,
        PRESS,
        RELEASE
    }

    static final class Release {
        final int key;
        final boolean logicalRelease;
        final boolean endsVoice;
        final boolean voiceTap;
        final boolean heldChanged;

        private Release(int key, boolean logicalRelease, boolean endsVoice, boolean voiceTap, boolean heldChanged) {
            this.key = key;
            this.logicalRelease = logicalRelease;
            this.endsVoice = endsVoice;
            this.voiceTap = voiceTap;
            this.heldChanged = heldChanged;
        }
    }

    private final Map<String, Integer> pressed = new HashMap<>();
    private final Set<Integer> heldKeys = new HashSet<>();
    private final Set<String> axesAwaitingRelease = new HashSet<>();
    private int voiceKey = DEFAULT_VOICE_KEY;
    private boolean voiceTapEnabled;
    private long pendingVoiceDownAt = -1;

    int voiceKey() { return voiceKey; }

    void setVoiceKey(int key) { voiceKey = key; }

    void setVoiceTapEnabled(boolean enabled) { voiceTapEnabled = enabled; }

    boolean confirmVoiceHold(long now) {
        if (pendingVoiceDownAt < 0 || now - pendingVoiceDownAt < VOICE_HOLD_MILLIS) return false;
        pendingVoiceDownAt = -1;
        return true;
    }

    boolean isHeld(int key) { return heldKeys.contains(key); }

    Press press(String token, int key, long now) {
        if (pressed.containsKey(token)) return Press.IGNORED;
        boolean alreadyPressed = pressed.containsValue(key);
        pressed.put(token, key);
        if (alreadyPressed) return Press.IGNORED;
        if (key == voiceKey) {
            if (!voiceTapEnabled) return Press.VOICE_NOW;
            pendingVoiceDownAt = now;
            return Press.VOICE_PENDING;
        }
        heldKeys.add(key);
        return Press.HELD_KEY;
    }

    Release release(String token, long now) {
        Integer key = pressed.remove(token);
        if (key == null) return null;
        if (pressed.containsValue(key)) return new Release(key, false, false, false, false);
        boolean endsVoice = key == voiceKey;
        boolean voiceTap = endsVoice && pendingVoiceDownAt >= 0 && now >= pendingVoiceDownAt
                && now - pendingVoiceDownAt < VOICE_HOLD_MILLIS;
        if (endsVoice) pendingVoiceDownAt = -1;
        return new Release(key, true, endsVoice, voiceTap, heldKeys.remove(key));
    }

    AxisAction axis(String token, int key, float value, boolean canControl) {
        if (value < AXIS_RELEASE_THRESHOLD) {
            axesAwaitingRelease.remove(token);
            return pressed.containsKey(token) ? AxisAction.RELEASE : AxisAction.NONE;
        }
        if (value > AXIS_PRESS_THRESHOLD) {
            if (!canControl) {
                axesAwaitingRelease.add(token);
                return AxisAction.NONE;
            }
            if (!axesAwaitingRelease.contains(token)) return AxisAction.PRESS;
        }
        return AxisAction.NONE;
    }

    byte[] heldKeysPacket() {
        byte[] packet = new byte[1 + heldKeys.size()];
        packet[0] = BridgeClient.HELD_KEYS;
        int index = 1;
        for (int key : heldKeys) packet[index++] = (byte) key;
        return packet;
    }

    boolean reset() {
        // An axis that was held stays blocked across reconnects until it returns to neutral.
        for (String token : pressed.keySet()) {
            if (token.startsWith("axis:")) axesAwaitingRelease.add(token);
        }
        pressed.clear();
        pendingVoiceDownAt = -1;
        boolean heldChanged = !heldKeys.isEmpty();
        heldKeys.clear();
        return heldChanged;
    }
}
