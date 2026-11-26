package app.kpb.remote;

final class ReconnectPolicy {
    static final int MAX_ATTEMPTS = 3;
    private static final long BASE_DELAY_MILLIS = 900;
    private int attempts;

    boolean canRetry(boolean hasCredential) {
        return hasCredential && attempts < MAX_ATTEMPTS;
    }

    long nextDelayMillis() {
        attempts++;
        return BASE_DELAY_MILLIS * attempts;
    }

    int attempts() { return attempts; }

    void reset() { attempts = 0; }
}
