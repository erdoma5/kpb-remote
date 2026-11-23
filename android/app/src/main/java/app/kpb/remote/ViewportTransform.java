package app.kpb.remote;

final class ViewportTransform {
    private static final float MAX_ZOOM = 4f;
    private float viewWidth, viewHeight;
    private int videoWidth, videoHeight;
    private float clipLeft, clipTop, clipWidth = 1, clipHeight = 1;
    private float baseWidth, baseHeight;
    private float zoom = 1, targetZoom = 1;
    private float left, top, targetLeft, targetTop;
    private float pinchAnchorX, pinchAnchorY;
    private boolean pinching;
    private boolean following;

    boolean ready() { return baseWidth > 0 && baseHeight > 0; }
    boolean isZoomed() { return zoom > 1.001f || targetZoom > 1.001f; }
    float zoom() { return zoom; }

    void setViewport(int width, int height) {
        if (width == viewWidth && height == viewHeight) return;
        float centerX = centerX(), centerY = centerY();
        viewWidth = width;
        viewHeight = height;
        fit(centerX, centerY);
    }

    void setVideoSize(int width, int height) {
        if (width <= 0 || height <= 0 || (width == videoWidth && height == videoHeight)) return;
        float centerX = centerX(), centerY = centerY();
        videoWidth = width;
        videoHeight = height;
        fit(centerX, centerY);
    }

    void setContentRect(float l, float t, float r, float b) {
        if (!(l >= 0 && t >= 0 && r <= 1 && b <= 1 && r - l > 0.02f && b - t > 0.02f)) return;
        float centerX = centerX(), centerY = centerY();
        clipLeft = l;
        clipTop = t;
        clipWidth = r - l;
        clipHeight = b - t;
        fit(centerX, centerY);
    }

    void reset() {
        zoom = 1;
        following = false;
        fit(0.5f, 0.5f);
    }

    void pinch(float factor, float oldX, float oldY, float newX, float newY) {
        if (!ready() || !Float.isFinite(factor) || factor <= 0) return;
        if (!pinching) {
            // Keep the same content point even when the displayed position is clamped.
            pinchAnchorX = (oldX - targetLeft) / (baseWidth * targetZoom);
            pinchAnchorY = (oldY - targetTop) / (baseHeight * targetZoom);
            pinching = true;
        }
        targetZoom = clamp(targetZoom * factor, 1, MAX_ZOOM);
        moveTo(newX - pinchAnchorX * baseWidth * targetZoom, newY - pinchAnchorY * baseHeight * targetZoom);
    }

    void endPinch() { pinching = false; }

    void pan(float dx, float dy) {
        moveTo(targetLeft + dx, targetTop + dy);
    }

    private void moveTo(float x, float y) {
        targetLeft = bound(x, viewWidth, baseWidth * targetZoom);
        targetTop = bound(y, viewHeight, baseHeight * targetZoom);
        following = false;
    }

    void stopFollowing() {
        if (!following) return;
        targetLeft = left;
        targetTop = top;
        following = false;
    }

    void beginGesture() {
        targetZoom = zoom;
        targetLeft = left;
        targetTop = top;
        following = false;
    }

    void follow(float x, float y) {
        if (!ready() || targetZoom <= 1.001f) return;
        float width = baseWidth * targetZoom, height = baseHeight * targetZoom;
        float cursorX = targetLeft + (x - clipLeft) * width / clipWidth;
        float cursorY = targetTop + (y - clipTop) * height / clipHeight;
        targetLeft = bound(targetLeft + edgeCorrection(cursorX, viewWidth), viewWidth, width);
        targetTop = bound(targetTop + edgeCorrection(cursorY, viewHeight), viewHeight, height);
        following = true;
    }

    boolean animate(float dt) {
        float blend = (float) -Math.expm1(-dt / (following ? 0.055f : 0.019f));
        zoom = approach(zoom, targetZoom, blend, 0.0002f);
        left = approachPosition(left, targetLeft, blend, viewWidth, dt);
        top = approachPosition(top, targetTop, blend, viewHeight, dt);
        return zoom != targetZoom || left != targetLeft || top != targetTop;
    }

    private float approachPosition(float value, float target, float blend, float length, float dt) {
        float next = approach(value, target, blend, 0.2f);
        if (!following || zoom != targetZoom) return next;
        float maxStep = 1.4f * length * dt;
        return value + clamp(next - value, -maxStep, maxStep);
    }

    float frameWidth() { return contentWidth() / clipWidth; }
    float frameHeight() { return contentHeight() / clipHeight; }
    float frameLeft() { return left - clipLeft * frameWidth(); }
    float frameTop() { return top - clipTop * frameHeight(); }
    float pixelX(float x) { return frameLeft() + x * frameWidth(); }
    float pixelY(float y) { return frameTop() + y * frameHeight(); }
    float sourceX(float x) { return (x - left) / contentWidth(); }
    float sourceY(float y) { return (y - top) / contentHeight(); }
    float topBand() { return Math.max(0, top); }
    float bottomBand() { return Math.max(0, viewHeight - top - contentHeight()); }

    boolean containsPoint(float x, float y) {
        return x >= clipLeft && x <= clipLeft + clipWidth && y >= clipTop && y <= clipTop + clipHeight;
    }

    private float centerX() { return ready() ? (viewWidth / 2 - left) / contentWidth() : 0.5f; }
    private float centerY() { return ready() ? (viewHeight / 2 - top) / contentHeight() : 0.5f; }
    private float contentWidth() { return baseWidth * zoom; }
    private float contentHeight() { return baseHeight * zoom; }

    private void fit(float centerX, float centerY) {
        endPinch();
        float width = videoWidth * clipWidth, height = videoHeight * clipHeight;
        if (width <= 0 || height <= 0 || viewWidth <= 0 || viewHeight <= 0) {
            baseWidth = baseHeight = 0;
            return;
        }
        float scale = Math.min(viewWidth / width, viewHeight / height);
        baseWidth = width * scale;
        baseHeight = height * scale;
        place(viewWidth / 2 - centerX * contentWidth(), viewHeight / 2 - centerY * contentHeight());
    }

    private void place(float x, float y) {
        targetZoom = zoom;
        following = false;
        left = targetLeft = bound(x, viewWidth, contentWidth());
        top = targetTop = bound(y, viewHeight, contentHeight());
    }

    private static float bound(float position, float viewport, float content) {
        return content <= viewport ? (viewport - content) / 2 : clamp(position, viewport - content, 0);
    }

    private static float edgeCorrection(float point, float length) {
        float margin = length * 0.18f;
        return clamp(point, margin, length - margin) - point;
    }

    static float approach(float value, float target, float blend, float tolerance) {
        float next = value + (target - value) * blend;
        return Math.abs(next - target) <= tolerance ? target : next;
    }

    private static float clamp(float value, float min, float max) {
        return Math.max(min, Math.min(max, value));
    }
}
