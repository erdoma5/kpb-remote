package app.kpb.remote;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.view.Choreographer;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.widget.FrameLayout;
import java.nio.charset.StandardCharsets;

final class ScreenViewport extends FrameLayout {
    private enum CameraGesture { NONE, ZOOM, PAN }

    interface TapListener {
        boolean tap(int token, float x, float y);
    }

    interface ZoomListener {
        void changed(float zoom);
    }

    private final ScreenTextureRenderer renderer;
    private final CursorView cursor;
    private final DesktopHud hud;
    private final TapListener tapListener;
    private final ZoomListener zoomListener;
    private final float touchSlop;
    private final ViewportTransform transform = new ViewportTransform();
    private final Choreographer choreographer = Choreographer.getInstance();
    private final Choreographer.FrameCallback frame = this::drawFrame;
    private boolean framePosted;
    private long lastFrame;
    private boolean touching;
    private CameraGesture cameraGesture = CameraGesture.NONE;
    private float lastFocusX, lastFocusY, lastSpan;
    private int touchToken, framesUntilTouchReady;
    private boolean sourceChanging;
    private boolean videoPresented;
    private boolean retainingFrame;
    private byte[] pendingSourceInfo;
    private boolean tapCandidate;
    private float downX, downY, tapSlopSquared;
    private float ringX, ringY, ringProgress = 1;
    private long ringStart;
    private boolean cursorVisible, cursorDrawn;
    private float pointerX, pointerY, drawX, drawY;
    private float sentZoom = 1;
    private long lastZoomReport;
    private float appliedScaleX, appliedScaleY, appliedLeft, appliedTop;

    ScreenViewport(Context context, TapListener tapListener, ZoomListener zoomListener) {
        super(context);
        this.tapListener = tapListener;
        this.zoomListener = zoomListener;
        touchSlop = ViewConfiguration.get(context).getScaledTouchSlop();
        setBackgroundColor(Color.BLACK);
        renderer = new ScreenTextureRenderer(context);
        renderer.setPivotX(0);
        renderer.setPivotY(0);
        cursor = new CursorView(context);
        hud = new DesktopHud(context);
        addView(renderer, new LayoutParams(-1, -1));
        addView(cursor, new LayoutParams(-1, -1));
        addView(hud, new LayoutParams(-1, -1));
        setContentDescription("Mac 桌面，轻点单击，双指缩放，放大后可拖动");
    }

    ScreenTextureRenderer video() { return renderer; }
    boolean sourceReady() { return !sourceChanging; }
    boolean hasPresentedFrame() { return videoPresented; }
    void setVoiceState(DesktopHud.VoiceState state) { hud.setVoiceState(state); }
    void setReconnecting(boolean reconnecting) { hud.setReconnecting(reconnecting); }
    void actionFeedback(int phase, String title, String keys) { hud.actionFeedback(phase, title, keys); }
    void clearHeldFeedback() { hud.clearHeldAction(); }

    void retainFrameForReconnect() {
        retainingFrame = true;
        setTouchTarget(0);
        transform.stopFollowing();
        cursorVisible = false;
        ringProgress = 1;
        // The TextureView holds the last decoded buffer after its producer stops.
        // Keep composing that buffer locally while the replacement stream connects.
        hud.setVoiceState(DesktopHud.VoiceState.IDLE);
        hud.setReconnecting(true);
        scheduleFrame();
    }

    void setVideoSize(int width, int height) {
        tapCandidate = false;
        renderer.setVideoSize(width, height);
        transform.setVideoSize(width, height);
        scheduleFrame();
    }

    void onVideoFramePresented() {
        boolean needsLayout = !videoPresented;
        videoPresented = true;
        if (framesUntilTouchReady > 0) framesUntilTouchReady--;
        if (sourceChanging && touchToken != 0 && framesUntilTouchReady == 0) {
            sourceChanging = false;
            needsLayout = true;
        }
        if (needsLayout || pendingSourceInfo != null) scheduleFrame();
    }

    void cancelTap() {
        tapCandidate = false;
    }

    void receiveViewport(byte[] message) {
        if (message.length < 2) return;
        int kind = Byte.toUnsignedInt(message[1]);
        if (kind == BridgeClient.VIEWPORT_SWITCHING && message.length == 2) {
            sourceChanging = true;
            setTouchTarget(0);
            pendingSourceInfo = null;
            scheduleFrame();
        } else if (kind == BridgeClient.VIEWPORT_RESET && message.length == 2) {
            cursorVisible = false;
            setTouchTarget(0);
            ringProgress = 1;
            transform.setContentRect(0, 0, 1, 1);
            transform.reset();
            scheduleFrame();
        } else if (kind == BridgeClient.VIEWPORT_CONTENT && message.length == 10) {
            setTouchTarget(0);
            transform.setContentRect(unit(message, 2), unit(message, 4), unit(message, 6), unit(message, 8));
            scheduleFrame();
        } else if (kind == BridgeClient.VIEWPORT_TOUCH_TARGET && message.length == 6) {
            int token = 0;
            for (int i = 2; i < 6; i++) token = (token << 8) | Byte.toUnsignedInt(message[i]);
            setTouchTarget(token);
        } else if (kind == BridgeClient.VIEWPORT_SOURCE_INFO && message.length >= 6) {
            pendingSourceInfo = message;
            scheduleFrame();
        } else if (kind == BridgeClient.VIEWPORT_POINTER && message.length == 6) {
            float x = unit(message, 2), y = unit(message, 4);
            boolean moved = x != pointerX || y != pointerY;
            pointerX = x;
            pointerY = y;
            if (!cursorVisible) {
                drawX = pointerX;
                drawY = pointerY;
                cursorVisible = true;
            }
            if (moved && !touching && cameraGesture == CameraGesture.NONE && ringProgress >= 1) {
                transform.follow(x, y);
            }
            scheduleFrame();
        } else if (kind == BridgeClient.VIEWPORT_HIDDEN && message.length == 2) {
            cursorVisible = false;
            transform.stopFollowing();
            scheduleFrame();
        }
    }

    private void setTouchTarget(int token) {
        touchToken = token;
        // Geometry arrives over the control connection, independently of the video.
        framesUntilTouchReady = token == 0 ? 0 : 2;
        tapCandidate = false;
    }

    @Override protected void onSizeChanged(int w, int h, int oldw, int oldh) {
        super.onSizeChanged(w, h, oldw, oldh);
        tapCandidate = false;
        transform.setViewport(w, h);
        scheduleFrame();
    }

    @Override protected void onDetachedFromWindow() {
        choreographer.removeFrameCallback(frame);
        framePosted = false;
        lastFrame = 0;
        touching = false;
        setCameraGesture(CameraGesture.NONE);
        tapCandidate = false;
        super.onDetachedFromWindow();
    }

    @Override public boolean onTouchEvent(MotionEvent event) {
        int action = event.getActionMasked();
        switch (action) {
            case MotionEvent.ACTION_DOWN:
                touching = true;
                transform.beginGesture();
                downX = event.getX();
                downY = event.getY();
                float tapSlop = transform.isZoomed() ? touchSlop * 0.5f : touchSlop;
                tapSlopSquared = tapSlop * tapSlop;
                tapCandidate = touchToken != 0 && framesUntilTouchReady == 0 && transform.ready()
                        && insideSource(transform.sourceX(downX), transform.sourceY(downY));
                updateFingers(event, -1, false);
                return true;
            case MotionEvent.ACTION_POINTER_DOWN:
                tapCandidate = false;
                setCameraGesture(CameraGesture.ZOOM);
                scheduleFrame();
                updateFingers(event, -1, false);
                return true;
            case MotionEvent.ACTION_MOVE:
                if (tapCandidate && movedOutsideSlop(event)) tapCandidate = false;
                if (!tapCandidate) {
                    for (int i = 0; i < event.getHistorySize(); i++) updateFingers(event, -1, i, true);
                    updateFingers(event, -1, true);
                }
                return true;
            case MotionEvent.ACTION_POINTER_UP:
                updateFingers(event, event.getActionIndex(), false);
                return true;
            case MotionEvent.ACTION_CANCEL:
            case MotionEvent.ACTION_UP:
                if (action == MotionEvent.ACTION_UP) {
                    boolean moved = movedOutsideSlop(event);
                    if (tapCandidate && !moved
                            && event.getEventTime() - event.getDownTime() < ViewConfiguration.getLongPressTimeout()) {
                        tapAt(event.getX(), event.getY());
                    } else if (cameraGesture == CameraGesture.PAN || (cameraGesture == CameraGesture.NONE && moved)) {
                        updateFingers(event, -1, true);
                    }
                }
                touching = false;
                tapCandidate = false;
                transform.endPinch();
                if (cameraGesture != CameraGesture.NONE) scheduleFrame();
                return true;
            default:
                return super.onTouchEvent(event);
        }
    }

    private boolean movedOutsideSlop(MotionEvent event) {
        for (int i = 0; i < event.getHistorySize(); i++) {
            if (outsideSlop(event.getHistoricalX(i), event.getHistoricalY(i))) return true;
        }
        return outsideSlop(event.getX(), event.getY());
    }

    private boolean outsideSlop(float x, float y) {
        float dx = x - downX, dy = y - downY;
        return dx * dx + dy * dy > tapSlopSquared;
    }

    private static boolean insideSource(float x, float y) {
        return x >= 0 && x <= 1 && y >= 0 && y <= 1;
    }

    private void tapAt(float x, float y) {
        float sourceX = transform.sourceX(x), sourceY = transform.sourceY(y);
        if (!insideSource(sourceX, sourceY) || !tapListener.tap(touchToken, sourceX, sourceY)) return;
        ringX = x;
        ringY = y;
        ringStart = System.nanoTime();
        ringProgress = 0;
        scheduleFrame();
    }

    private void updateFingers(MotionEvent event, int skipped, boolean move) {
        updateFingers(event, skipped, -1, move);
    }

    private void updateFingers(MotionEvent event, int skipped, int history, boolean move) {
        int first = skipped == 0 ? 1 : 0;
        int second = first + 1 == skipped ? first + 2 : first + 1;
        float x = fingerX(event, first, history), y = fingerY(event, first, history);
        float span = 0;
        boolean twoFingers = second < event.getPointerCount();
        if (twoFingers) {
            float dx = fingerX(event, second, history) - x, dy = fingerY(event, second, history) - y;
            span = (float) Math.hypot(dx, dy);
            x += dx / 2;
            y += dy / 2;
        }
        if (!move) {
            transform.endPinch();
        } else if (twoFingers) {
            setCameraGesture(CameraGesture.ZOOM);
            float ratio = span > 0 && lastSpan > 0 ? span / lastSpan : 1;
            transform.pinch(ratio, lastFocusX, lastFocusY, x, y);
            scheduleFrame();
        } else if (transform.isZoomed() && (x != lastFocusX || y != lastFocusY)) {
            setCameraGesture(CameraGesture.PAN);
            transform.pan(x - lastFocusX, y - lastFocusY);
            scheduleFrame();
        }
        lastFocusX = x;
        lastFocusY = y;
        lastSpan = span;
    }

    private void setCameraGesture(CameraGesture gesture) {
        if (cameraGesture == gesture) return;
        cameraGesture = gesture;
        switch (gesture) {
            case ZOOM: hud.setTouchAction("缩放画面"); break;
            case PAN: hud.setTouchAction("平移画面"); break;
            case NONE: hud.setTouchAction(""); break;
        }
    }

    private static float fingerX(MotionEvent event, int pointer, int history) {
        return history < 0 ? event.getX(pointer) : event.getHistoricalX(pointer, history);
    }

    private static float fingerY(MotionEvent event, int pointer, int history) {
        return history < 0 ? event.getY(pointer) : event.getHistoricalY(pointer, history);
    }

    private void scheduleFrame() {
        if (framePosted) return;
        framePosted = true;
        choreographer.postFrameCallback(frame);
    }

    private void drawFrame(long now) {
        framePosted = false;
        float dt = lastFrame == 0 ? 1f / 60 : Math.min(0.05f, (now - lastFrame) / 1_000_000_000f);
        lastFrame = now;
        boolean moving = transform.animate(dt);
        if (!touching && !moving) setCameraGesture(CameraGesture.NONE);
        float zoom = transform.zoom();
        if (!retainingFrame && zoom != sentZoom
                && (!moving || (now - lastZoomReport >= 45_000_000 && Math.abs(zoom - sentZoom) >= 0.02f))) {
            sentZoom = zoom;
            lastZoomReport = now;
            zoomListener.changed(zoom);
        }
        if (cursorVisible) {
            float blend = (float) -Math.expm1(-dt / 0.009f);
            drawX = ViewportTransform.approach(drawX, pointerX, blend, 0.25f / transform.frameWidth());
            drawY = ViewportTransform.approach(drawY, pointerY, blend, 0.25f / transform.frameHeight());
            moving |= drawX != pointerX || drawY != pointerY;
        }
        if (ringProgress < 1) {
            ringProgress = Math.max(0, Math.min(1, (now - ringStart) / 280_000_000f));
            moving |= ringProgress < 1;
        }
        updateVideoTransform();
        if (videoPresented && !sourceChanging && pendingSourceInfo != null) {
            byte[] info = pendingSourceInfo;
            pendingSourceInfo = null;
            hud.setSource(Byte.toUnsignedInt(info[2]), Byte.toUnsignedInt(info[3]), Byte.toUnsignedInt(info[4]),
                    new String(info, 5, info.length - 5, StandardCharsets.UTF_8));
        }
        hud.place(transform.topBand(), transform.bottomBand(), videoPresented && transform.ready(), sourceChanging);
        boolean drawCursor = ringProgress < 1 || showsPointer();
        if (drawCursor || cursorDrawn) cursor.invalidate();
        cursorDrawn = drawCursor;
        if (moving) scheduleFrame();
        else lastFrame = 0;
    }

    private void updateVideoTransform() {
        if (!transform.ready() || getWidth() == 0 || getHeight() == 0) return;
        float scaleX = transform.frameWidth() / getWidth(), scaleY = transform.frameHeight() / getHeight();
        float left = transform.frameLeft(), top = transform.frameTop();
        if (scaleX == appliedScaleX && scaleY == appliedScaleY && left == appliedLeft && top == appliedTop) return;
        appliedScaleX = scaleX;
        appliedScaleY = scaleY;
        appliedLeft = left;
        appliedTop = top;
        renderer.setScaleX(scaleX);
        renderer.setScaleY(scaleY);
        renderer.setTranslationX(left);
        renderer.setTranslationY(top);
    }

    private boolean showsPointer() {
        return cameraGesture == CameraGesture.NONE && cursorVisible && transform.ready()
                && transform.containsPoint(drawX, drawY);
    }

    private static float unit(byte[] bytes, int offset) {
        return ((Byte.toUnsignedInt(bytes[offset]) << 8) | Byte.toUnsignedInt(bytes[offset + 1])) / 65535f;
    }

    private final class CursorView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path arrow = new Path();
        private final float density;

        CursorView(Context context) {
            super(context);
            density = context.getResources().getDisplayMetrics().density;
            float size = 15 * density;
            arrow.moveTo(0, 0);
            arrow.lineTo(0, size);
            arrow.lineTo(size * 0.31f, size * 0.73f);
            arrow.lineTo(size * 0.54f, size * 1.18f);
            arrow.lineTo(size * 0.73f, size * 1.08f);
            arrow.lineTo(size * 0.49f, size * 0.64f);
            arrow.lineTo(size * 0.88f, size * 0.64f);
            arrow.close();
            paint.setStrokeJoin(Paint.Join.ROUND);
            setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        }

        @Override protected void onDraw(Canvas canvas) {
            if (ringProgress < 1) {
                float radius = (10 + 7 * ringProgress) * density;
                float opacity = 1 - ringProgress;
                paint.setStyle(Paint.Style.STROKE);
                paint.setColor(Color.BLACK);
                paint.setAlpha(Math.round(160 * opacity));
                paint.setStrokeWidth(4 * density);
                canvas.drawCircle(ringX, ringY, radius, paint);
                paint.setColor(Color.WHITE);
                paint.setAlpha(Math.round(255 * opacity));
                paint.setStrokeWidth(2 * density);
                canvas.drawCircle(ringX, ringY, radius, paint);
                return;
            }
            if (!showsPointer()) return;
            canvas.save();
            canvas.translate(transform.pixelX(drawX), transform.pixelY(drawY));
            paint.setStyle(Paint.Style.STROKE);
            paint.setColor(Color.BLACK);
            paint.setStrokeWidth(1.8f * density);
            canvas.drawPath(arrow, paint);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.WHITE);
            canvas.drawPath(arrow, paint);
            canvas.restore();
        }
    }
}
