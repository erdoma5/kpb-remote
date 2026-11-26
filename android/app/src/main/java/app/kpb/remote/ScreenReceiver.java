package app.kpb.remote;

import android.content.Context;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.os.Handler;
import android.os.Looper;

import org.webrtc.DataChannel;
import org.webrtc.DefaultVideoDecoderFactory;
import org.webrtc.EglBase;
import org.webrtc.IceCandidate;
import org.webrtc.MediaConstraints;
import org.webrtc.MediaStream;
import org.webrtc.MediaStreamTrack;
import org.webrtc.PeerConnection;
import org.webrtc.PeerConnectionFactory;
import org.webrtc.RendererCommon;
import org.webrtc.RtpCapabilities;
import org.webrtc.RtpTransceiver;
import org.webrtc.SdpObserver;
import org.webrtc.SessionDescription;
import org.webrtc.VideoTrack;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

final class ScreenReceiver implements PeerConnection.Observer, RendererCommon.RendererEvents {
    interface Listener {
        void status(ScreenReceiver source, boolean ended, String message);
    }

    private static boolean rtcInitialized;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final ScreenViewport viewport;
    private final ScreenTextureRenderer renderer;
    private final BridgeClient bridge;
    private final int sessionId;
    private final Listener listener;
    private final boolean allowDetail;
    private EglBase egl;
    private PeerConnectionFactory factory;
    private PeerConnection peer;
    private VideoTrack track;
    private boolean rendererReady;
    private boolean offerSent;
    private boolean askedForDetail;
    private boolean localDescriptionReady;
    private boolean firstFrame;
    private boolean connected;
    private boolean closed;

    ScreenReceiver(ScreenViewport viewport, BridgeClient bridge, boolean allowDetail, Listener listener) {
        this.viewport = viewport;
        renderer = viewport.video();
        this.bridge = bridge;
        sessionId = bridge.newScreenSession();
        this.listener = listener;
        this.allowDetail = allowDetail;
    }

    void start(Context context) {
        try {
            if (!rtcInitialized) {
                PeerConnectionFactory.initialize(PeerConnectionFactory.InitializationOptions
                        .builder(context.getApplicationContext()).createInitializationOptions());
                rtcInitialized = true;
            }
            egl = EglBase.create();
            renderer.init(egl.getEglBaseContext(), this, this::onPresentedFrame);
            rendererReady = true;
            factory = PeerConnectionFactory.builder()
                    .setVideoDecoderFactory(new DefaultVideoDecoderFactory(egl.getEglBaseContext()))
                    .createPeerConnectionFactory();
            PeerConnection.RTCConfiguration config = new PeerConnection.RTCConfiguration(Collections.emptyList());
            config.sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN;
            peer = factory.createPeerConnection(config, this);
            if (peer == null) { failed("无法建立 WebRTC 播放连接"); return; }
            RtpTransceiver video = peer.addTransceiver(MediaStreamTrack.MediaType.MEDIA_TYPE_VIDEO,
                    new RtpTransceiver.RtpTransceiverInit(RtpTransceiver.RtpTransceiverDirection.RECV_ONLY));
            List<RtpCapabilities.CodecCapability> codecs = new ArrayList<>();
            for (RtpCapabilities.CodecCapability codec : factory.getRtpReceiverCapabilities(MediaStreamTrack.MediaType.MEDIA_TYPE_VIDEO).codecs) {
                if ("H264".equalsIgnoreCase(codec.name)) codecs.add(codec);
            }
            if (video == null || codecs.isEmpty()) { failed("此设备没有可用的 H.264 视频解码器"); return; }
            video.setCodecPreferences(codecs);
            peer.createOffer(new DescriptionCallback() {
                @Override public void onCreateSuccess(SessionDescription description) {
                    ui.post(() -> {
                        if (closed) return;
                        peer.setLocalDescription(new DescriptionCallback() {
                            @Override public void onSetSuccess() {
                                ui.post(() -> { localDescriptionReady = true; sendOfferIfReady(); });
                            }
                        }, description);
                    });
                }
            }, new MediaConstraints());
            ui.postDelayed(() -> { if (!closed && !firstFrame) failed("等待 Mac 画面超时，请检查共享设置与 Wi-Fi"); }, 16_000);
        } catch (RuntimeException | LinkageError error) {
            failed("无法初始化安卓视频播放器");
        }
    }

    boolean acceptsSignal(int incomingSession) {
        return !closed && offerSent && BridgeClient.matchesScreenSession(sessionId, incomingSession);
    }

    void acceptAnswer(String sdp) {
        if (peer == null) return;
        peer.setRemoteDescription(new DescriptionCallback(), new SessionDescription(SessionDescription.Type.ANSWER, sdp));
    }

    private void sendOfferIfReady() {
        if (closed || !localDescriptionReady || offerSent || peer.iceGatheringState() != PeerConnection.IceGatheringState.COMPLETE) return;
        SessionDescription offer = peer.getLocalDescription();
        if (offer == null) { failed("没有可用的视频连接描述"); return; }
        byte[] sdp = offer.description.getBytes(StandardCharsets.UTF_8);
        offerSent = true;
        askedForDetail = allowDetail && supportsDetailedVideo();
        if (!bridge.send(BridgeClient.VIDEO_DETAIL, (byte) (askedForDetail ? 1 : 0)) ||
                !bridge.sendScreenRequest(sessionId, BridgeClient.SCREEN_OFFER, sdp)) failed("无法向 Mac 请求视频");
    }

    private static boolean supportsDetailedVideo() {
        try {
            for (MediaCodecInfo codec : new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
                if (codec.isEncoder()) continue;
                for (String type : codec.getSupportedTypes()) {
                    if (!type.equalsIgnoreCase("video/avc")) continue;
                    MediaCodecInfo.VideoCapabilities video = codec.getCapabilitiesForType(type).getVideoCapabilities();
                    if (video != null && video.areSizeAndRateSupported(1440, 1080, 20)) return true;
                }
            }
        } catch (RuntimeException ignored) { }
        return false;
    }

    void close(boolean notify) {
        if (closed) return;
        closed = true;
        ui.removeCallbacksAndMessages(null);
        if (notify && offerSent) bridge.sendScreenRequest(sessionId, BridgeClient.SCREEN_STOP, new byte[0]);
        if (track != null) track.removeSink(renderer);
        if (peer != null) peer.dispose();
        if (rendererReady) renderer.release();
        if (factory != null) factory.dispose();
        if (egl != null) egl.release();
    }

    boolean canControl() { return !closed && firstFrame && connected; }
    boolean requestedDetail() { return askedForDetail; }

    private void failed(String reason) {
        if (!closed) listener.status(this, true, reason);
    }

    @Override public void onTrack(RtpTransceiver transceiver) {
        MediaStreamTrack remote = transceiver.getReceiver().track();
        if (remote instanceof VideoTrack) ui.post(() -> {
            if (closed) return;
            if (track != null) track.removeSink(renderer);
            track = (VideoTrack) remote;
            track.addSink(renderer);
        });
    }

    private void onPresentedFrame() {
        if (closed) return;
        viewport.onVideoFramePresented();
        if (firstFrame) return;
        firstFrame = true;
        // TextureView may call this while drawing. Remove the loading view after that traversal.
        ui.post(() -> {
            if (canControl()) listener.status(this, false, "正在播放 Mac 画面");
        });
    }

    @Override public void onFirstFrameRendered() {}

    @Override public void onFrameResolutionChanged(int width, int height, int rotation) {
        ui.post(() -> {
            if (!closed) viewport.setVideoSize(rotation % 180 == 0 ? width : height,
                    rotation % 180 == 0 ? height : width);
        });
    }
    @Override public void onConnectionChange(PeerConnection.PeerConnectionState state) {
        ui.post(() -> {
            if (closed) return;
            if (state == PeerConnection.PeerConnectionState.FAILED || state == PeerConnection.PeerConnectionState.CLOSED) {
                failed("视频连接已断开");
            } else if (state == PeerConnection.PeerConnectionState.CONNECTED) {
                connected = true;
                if (canControl()) listener.status(this, false, "正在播放 Mac 画面");
            } else if (connected) {
                connected = false;
                firstFrame = false;
                viewport.cancelTap();
                listener.status(this, false, "画面连接暂时中断，控制已暂停");
            }
        });
    }
    @Override public void onIceGatheringChange(PeerConnection.IceGatheringState state) {
        if (state == PeerConnection.IceGatheringState.COMPLETE) ui.post(this::sendOfferIfReady);
    }
    @Override public void onSignalingChange(PeerConnection.SignalingState state) {}
    @Override public void onIceConnectionChange(PeerConnection.IceConnectionState state) {}
    @Override public void onIceConnectionReceivingChange(boolean receiving) {}
    @Override public void onIceCandidate(IceCandidate candidate) {}
    @Override public void onIceCandidatesRemoved(IceCandidate[] candidates) {}
    @Override public void onAddStream(MediaStream stream) {}
    @Override public void onRemoveStream(MediaStream stream) {}
    @Override public void onDataChannel(DataChannel channel) {}
    @Override public void onRenegotiationNeeded() {}

    private class DescriptionCallback implements SdpObserver {
        @Override public void onCreateSuccess(SessionDescription description) {}
        @Override public void onSetSuccess() {}
        @Override public void onCreateFailure(String error) { ui.post(() -> failed("无法协商视频格式")); }
        @Override public void onSetFailure(String error) { ui.post(() -> failed("无法应用 WebRTC 视频配置")); }
    }
}
