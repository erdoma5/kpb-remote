package app.kpb.remote;

import android.content.Context;
import android.graphics.SurfaceTexture;
import android.view.TextureView;

import org.webrtc.EglBase;
import org.webrtc.GlRectDrawer;
import org.webrtc.RendererCommon;
import org.webrtc.SurfaceEglRenderer;
import org.webrtc.VideoFrame;
import org.webrtc.VideoSink;

import java.util.concurrent.CountDownLatch;

final class ScreenTextureRenderer extends TextureView implements VideoSink, TextureView.SurfaceTextureListener {
    private final SurfaceEglRenderer eglRenderer = new SurfaceEglRenderer("KPB stream");
    private boolean initialized;
    private int videoWidth, videoHeight;
    private Runnable onPresentedFrame;
    private long frameTimestamp;

    ScreenTextureRenderer(Context context) {
        super(context);
        setSurfaceTextureListener(this);
    }

    void init(EglBase.Context sharedContext, RendererCommon.RendererEvents events, Runnable onPresentedFrame) {
        eglRenderer.init(sharedContext, events, EglBase.CONFIG_PLAIN, new GlRectDrawer());
        this.onPresentedFrame = onPresentedFrame;
        initialized = true;
        if (isAvailable()) onSurfaceTextureAvailable(getSurfaceTexture(), getWidth(), getHeight());
    }

    void setVideoSize(int width, int height) {
        videoWidth = width;
        videoHeight = height;
        SurfaceTexture texture = getSurfaceTexture();
        if (texture != null) sizeBuffer(texture);
    }

    void release() {
        if (!initialized) return;
        initialized = false;
        onPresentedFrame = null;
        eglRenderer.release();
    }

    @Override public void onFrame(VideoFrame frame) { eglRenderer.onFrame(frame); }

    @Override public void onSurfaceTextureAvailable(SurfaceTexture texture, int width, int height) {
        if (!initialized) return;
        frameTimestamp = 0;
        sizeBuffer(texture);
        eglRenderer.createEglSurface(texture);
    }

    @Override public void onSurfaceTextureSizeChanged(SurfaceTexture texture, int width, int height) {
        sizeBuffer(texture);
    }

    @Override public boolean onSurfaceTextureDestroyed(SurfaceTexture texture) {
        if (!initialized) return true;
        CountDownLatch released = new CountDownLatch(1);
        eglRenderer.releaseEglSurface(released::countDown);
        org.webrtc.ThreadUtils.awaitUninterruptibly(released);
        return true;
    }

    @Override public void onSurfaceTextureUpdated(SurfaceTexture texture) {
        long timestamp = texture.getTimestamp();
        if (timestamp != frameTimestamp && onPresentedFrame != null) {
            frameTimestamp = timestamp;
            onPresentedFrame.run();
        }
    }

    private void sizeBuffer(SurfaceTexture texture) {
        if (videoWidth > 0 && videoHeight > 0) texture.setDefaultBufferSize(videoWidth, videoHeight);
    }
}
