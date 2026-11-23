package app.kpb.remote;

import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.graphics.drawable.StateListDrawable;
import android.content.res.ColorStateList;
import android.widget.TextView;

final class RemoteStyle {
    static final int INK = 0xFFF2F6F3;
    static final int MUTED = 0xFFB2C5BF;
    static final int MINT = 0xFFA8E3C8;
    static final int DARK = 0xFF10201C;
    static final int CARD = 0xFF1B2829;
    static final int OUTLINE = 0xFF38514D;
    static final int ACTION = 0xFF263B37;

    private RemoteStyle() { }

    static int dp(Context context, int value) {
        return Math.round(value * context.getResources().getDisplayMetrics().density);
    }

    static GradientDrawable round(Context context, int fill, int radius, int border) {
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(fill);
        shape.setCornerRadius(dp(context, radius));
        if (border != 0) shape.setStroke(dp(context, 1), border);
        return shape;
    }

    static RippleDrawable button(Context context, boolean primary) {
        StateListDrawable surface = new StateListDrawable();
        surface.addState(new int[]{android.R.attr.state_focused},
                round(context, primary ? 0xFFC0F3D9 : 0xFF344D45, 12, primary ? DARK : MINT));
        surface.addState(new int[0], round(context, primary ? MINT : ACTION, 12, primary ? 0 : OUTLINE));
        return new RippleDrawable(ColorStateList.valueOf(0x2875A390), surface, null);
    }

    static void type(TextView view, int size, int color, String family) {
        view.setTextSize(size);
        view.setTextColor(color);
        view.setTypeface(Typeface.create(family, Typeface.NORMAL));
    }
}
