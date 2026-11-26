package app.kpb.remote;

import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class ViewportTransformTest {
    @Test public void fitsFourByThreeVideoIntoViewport() {
        ViewportTransform transform = new ViewportTransform();
        transform.setViewport(960, 720);
        transform.setVideoSize(1440, 1080);

        assertTrue(transform.ready());
        assertEquals(960, transform.frameWidth(), 0.001f);
        assertEquals(720, transform.frameHeight(), 0.001f);
        assertEquals(0, transform.topBand(), 0.001f);
        assertEquals(0, transform.bottomBand(), 0.001f);
        assertEquals(0.5f, transform.sourceX(480), 0.001f);
    }

    @Test public void pinchKeepsAnchorAndClampsZoomToFour() {
        ViewportTransform transform = readyTransform();
        transform.pinch(2, 480, 360, 480, 360);
        settle(transform);

        assertEquals(2, transform.zoom(), 0.001f);
        assertEquals(0.5f, transform.sourceX(480), 0.001f);
        assertEquals(0.5f, transform.sourceY(360), 0.001f);

        transform.beginGesture();
        transform.pinch(4, 480, 360, 480, 360);
        settle(transform);
        assertEquals(4, transform.zoom(), 0.001f);
    }

    @Test public void panCannotMoveContentBeyondItsEdges() {
        ViewportTransform transform = readyTransform();
        transform.pinch(2, 480, 360, 480, 360);
        settle(transform);
        transform.beginGesture();
        transform.pan(10_000, 10_000);
        settle(transform);

        assertEquals(0, transform.pixelX(0), 0.001f);
        assertEquals(0, transform.pixelY(0), 0.001f);
        assertTrue(transform.isZoomed());
    }

    @Test public void invalidContentRectDoesNotReplaceValidCrop() {
        ViewportTransform transform = readyTransform();
        transform.setContentRect(0.1f, 0.1f, 0.9f, 0.9f);
        float width = transform.frameWidth();

        transform.setContentRect(-1, 0, 2, 2);

        assertEquals(width, transform.frameWidth(), 0.001f);
        assertTrue(transform.containsPoint(0.5f, 0.5f));
        assertFalse(transform.containsPoint(0.05f, 0.5f));
    }

    private static ViewportTransform readyTransform() {
        ViewportTransform transform = new ViewportTransform();
        transform.setViewport(960, 720);
        transform.setVideoSize(1440, 1080);
        return transform;
    }

    private static void settle(ViewportTransform transform) {
        for (int i = 0; i < 100; i++) transform.animate(1 / 60f);
    }
}
