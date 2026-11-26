package app.kpb.remote;

import java.util.HashMap;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;

/** Physical keys shown in the Mac model, independent of the current desktop source. */
final class KeyPreviewInput {
    private final Map<String, Integer> pressed = new HashMap<>();
    private int subscription;

    boolean setSubscription(int id) {
        if (id < 0 || id > 255 || id == subscription) return false;
        subscription = id;
        clear();
        return true;
    }

    boolean press(String token, int key) {
        if (subscription == 0 || key < 1 || key > 18 || key == 15 || pressed.containsKey(token)) return false;
        boolean changed = !pressed.containsValue(key);
        pressed.put(token, key);
        return changed;
    }

    boolean release(String token) {
        Integer key = pressed.remove(token);
        return key != null && !pressed.containsValue(key);
    }

    boolean axis(String token, int key, float value) {
        if (value < RemoteInputController.AXIS_RELEASE_THRESHOLD) return release(token);
        return value > RemoteInputController.AXIS_PRESS_THRESHOLD && press(token, key);
    }

    boolean clear() {
        boolean changed = !pressed.isEmpty();
        pressed.clear();
        return changed;
    }

    byte[] packet() {
        if (subscription == 0) return null;
        Set<Integer> keys = new TreeSet<>(pressed.values());
        byte[] packet = new byte[keys.size() + 2];
        packet[0] = BridgeClient.KEY_PREVIEW_STATE;
        packet[1] = (byte) subscription;
        int index = 2;
        for (int key : keys) packet[index++] = (byte) key;
        return packet;
    }
}
