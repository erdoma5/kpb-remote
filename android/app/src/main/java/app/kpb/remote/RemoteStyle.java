package app.kpb.remote;

import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.graphics.drawable.StateListDrawable;
import android.content.res.ColorStateList;
import android.widget.Button;
import android.widget.TextView;

final class RemoteStyle {
    static final int INK = 0xFFF5F5F7;
    static final int MUTED = 0xFFAEAEB2;
    static final int ACCENT = 0xFF0A84FF;
    static final int ACCENT_TEXT = 0xFF64D2FF;
    static final int ON_ACCENT = 0xFFFFFFFF;
    static final int DARK = 0xFF1C1C1E;
    static final int CARD = 0xFF2C2C2E;
    static final int OUTLINE = 0xFF48484A;
    static final int ACTION = 0xFF3A3A3C;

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
                round(context, primary ? 0xFF409CFF : 0xFF48484A, 12, primary ? DARK : ACCENT_TEXT));
        surface.addState(new int[0], round(context, primary ? ACCENT : ACTION, 12, primary ? 0 : OUTLINE));
        return new RippleDrawable(ColorStateList.valueOf(0x2864D2FF), surface, null);
    }

    static void styleButton(Button view, boolean primary) {
        view.setFocusableInTouchMode(true);
        if (Boolean.valueOf(primary).equals(view.getTag())) return;
        view.setTag(primary);
        view.setBackground(button(view.getContext(), primary));
        type(view, 14, primary ? ON_ACCENT : INK, "sans-serif-medium");
        view.setPadding(dp(view.getContext(), 10), 0, dp(view.getContext(), 10), 0);
    }

    static void type(TextView view, int size, int color, String family) {
        view.setTextSize(size);
        view.setTextColor(color);
        view.setTypeface(Typeface.create(family, Typeface.NORMAL));
    }
}
