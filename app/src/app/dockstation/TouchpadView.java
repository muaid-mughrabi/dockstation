package app.dockstation;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;

/**
 * The phone as a touchpad for Linux on the monitor:
 *   one finger moves the pointer, a tap clicks,
 *   two fingers scroll, a two-finger tap right-clicks,
 *   touch, hold still for half a second, then move: drag (left button held).
 */
final class TouchpadView extends View {
    private static final long TAP_MS = 250;
    private static final long HOLD_MS = 500;
    private static final float SCROLL_STEP_PX = 45;   // finger travel per wheel click

    private final TouchpadActivity owner;
    private final float slop;
    private final Paint hint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float lastX, lastY, startX, startY, scrollAccY, scrollAccX, restX, restY;
    private long downAt;
    private int maxPointers;
    private boolean moved, dragging;

    TouchpadView(TouchpadActivity owner) {
        super(owner);
        this.owner = owner;
        slop = 12 * getResources().getDisplayMetrics().density;
        hint.setColor(0xFF6B7A8F);
        hint.setTextAlign(Paint.Align.CENTER);
        hint.setTextSize(15 * getResources().getDisplayMetrics().scaledDensity);
        setBackgroundColor(0xFF1B2230);
    }

    @Override
    protected void onDraw(Canvas c) {
        super.onDraw(c);
        float x = getWidth() / 2f, y = getHeight() / 2f, line = hint.getTextSize() * 1.6f;
        c.drawText("Touchpad for the monitor", x, y - line, hint);
        c.drawText("tap: click · two fingers: scroll, tap = right click", x, y, hint);
        c.drawText("hold still, then move: drag", x, y + line, hint);
    }

    private final Runnable holdCheck = new HoldCheck(this);

    void hold() {   // still down, not moved, one finger: start a drag
        if (!moved && maxPointers == 1 && !dragging) {
            dragging = true;
            performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
            owner.send("b 1 1");
        }
    }

    @Override
    public boolean onTouchEvent(MotionEvent e) {
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                downAt = e.getEventTime();
                startX = lastX = e.getX();
                startY = lastY = e.getY();
                maxPointers = 1;
                moved = dragging = false;
                scrollAccX = scrollAccY = 0;
                postDelayed(holdCheck, HOLD_MS);
                return true;
            case MotionEvent.ACTION_POINTER_DOWN:
                maxPointers = Math.max(maxPointers, e.getPointerCount());
                lastX = avgX(e);
                lastY = avgY(e);
                removeCallbacks(holdCheck);
                return true;
            case MotionEvent.ACTION_POINTER_UP:
                lastX = avgX(e);   // the remaining fingers continue from here
                lastY = avgY(e);
                return true;
            case MotionEvent.ACTION_MOVE:
                float x = avgX(e), y = avgY(e), dx = x - lastX, dy = y - lastY;
                lastX = x;
                lastY = y;
                if (!moved && Math.hypot(x - startX, y - startY) > slop) {
                    moved = true;
                    removeCallbacks(holdCheck);
                }
                if (!moved) return true;
                if (e.getPointerCount() >= 2) {
                    scroll(dx, dy);
                } else if (maxPointers == 1) {
                    pointer(dx, dy);
                }
                return true;
            case MotionEvent.ACTION_UP:
                removeCallbacks(holdCheck);
                if (dragging) {
                    owner.send("b 1 0");
                } else if (!moved && e.getEventTime() - downAt < TAP_MS) {
                    int button = maxPointers >= 2 ? 3 : 1;
                    owner.send("b " + button + " 1");
                    owner.send("b " + button + " 0");
                    owner.afterKey();
                }
                dragging = false;
                return true;
            case MotionEvent.ACTION_CANCEL:
                removeCallbacks(holdCheck);
                if (dragging) owner.send("b 1 0");
                dragging = false;
                return true;
            default:
                return true;
        }
    }

    private void pointer(float dx, float dy) {
        // Faster finger, further pointer: the monitor is much wider than the phone.
        float speed = (float) Math.hypot(dx, dy);
        float gain = Math.min(4.5f, 1.6f + speed * 0.08f);
        restX += dx * gain;
        restY += dy * gain;
        int mx = (int) restX, my = (int) restY;
        if (mx == 0 && my == 0) return;
        restX -= mx;
        restY -= my;
        owner.send("m " + mx + " " + my);
    }

    private void scroll(float dx, float dy) {
        // Like on the phone: fingers up, content up (= wheel down).
        scrollAccY += dy;
        scrollAccX += dx;
        while (scrollAccY <= -SCROLL_STEP_PX) { click(5); scrollAccY += SCROLL_STEP_PX; }
        while (scrollAccY >= SCROLL_STEP_PX) { click(4); scrollAccY -= SCROLL_STEP_PX; }
        while (scrollAccX <= -SCROLL_STEP_PX) { click(7); scrollAccX += SCROLL_STEP_PX; }
        while (scrollAccX >= SCROLL_STEP_PX) { click(6); scrollAccX -= SCROLL_STEP_PX; }
    }

    private void click(int button) {
        owner.send("b " + button + " 1");
        owner.send("b " + button + " 0");
    }

    private static float avgX(MotionEvent e) {
        float s = 0;
        int n = e.getPointerCount(), skip = upIndex(e);
        for (int i = 0; i < n; i++) if (i != skip) s += e.getX(i);
        return s / (skip >= 0 ? n - 1 : n);
    }

    private static float avgY(MotionEvent e) {
        float s = 0;
        int n = e.getPointerCount(), skip = upIndex(e);
        for (int i = 0; i < n; i++) if (i != skip) s += e.getY(i);
        return s / (skip >= 0 ? n - 1 : n);
    }

    /** The finger being lifted in a POINTER_UP event (not part of the average), else -1. */
    private static int upIndex(MotionEvent e) {
        return e.getActionMasked() == MotionEvent.ACTION_POINTER_UP ? e.getActionIndex() : -1;
    }

    /** Static, top-level-style helper (Termux's d8 handles no inner classes). */
    private static final class HoldCheck implements Runnable {
        private final TouchpadView view;

        HoldCheck(TouchpadView view) {
            this.view = view;
        }

        @Override
        public void run() {
            view.hold();
        }
    }
}
