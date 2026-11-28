package app.dockstation;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.AccessibilityServiceInfo;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.util.SparseArray;
import android.view.Display;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityWindowInfo;

import java.util.List;

/**
 * Keeps the external keyboard and mouse on the Linux desktop while you use the phone.
 *
 * Android gives keyboard and mouse to whichever display has focus, and touching the phone gives
 * it focus. While the Linux desktop is in front on the monitor but the phone has focus, this
 * service takes the external keyboard and mouse events and sends them straight into Linux
 * (dockstation-input, XTest). The phone keeps its focus, so touch and its on-screen keyboard work
 * normally. When the monitor has focus, input takes Android's normal path to Termux:X11.
 *
 * On/off: "Monitor input" quick-settings tile ({@link Prefs#monitorInput}).
 */
public final class InputRouterService extends AccessibilityService {
    private static final String TERMUX_X11 = "com.termux.x11";
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable check = new Check(this);
    private InputLink link;
    private boolean forwarding;
    private float restX, restY;   // sub-pixel remainder of relative mouse motion
    private int lastFocused = -2;    // for "status"
    private String lastFront;

    @Override
    protected void onServiceConnected() {
        link = new InputLink(this);
        main.post(check);
    }

    @Override
    public void onAccessibilityEvent(AccessibilityEvent event) {
        int t = event.getEventType();
        if (t == AccessibilityEvent.TYPE_WINDOWS_CHANGED
                || t == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            main.removeCallbacks(check);
            main.postDelayed(check, 100);
        }
    }

    @Override
    public void onInterrupt() {}

    @Override
    public void onDestroy() {
        main.removeCallbacks(check);
        if (link != null) link.close();
        super.onDestroy();
    }

    /** One-line state for the "status" command. */
    static String status(android.content.Context c) {
        InputRouterService s = Holder.instance;
        return "service=" + (s != null ? "running" : "not-running")
                + " forwarding=" + (s != null && s.forwarding)
                + " monitorInput=" + Prefs.monitorInput(c)
                + " token=" + (Prefs.token(c) != null)
                + " monitor=" + Screens.externalDisplay(c)
                + " lastFocusedDisplay=" + (s != null ? s.lastFocused : -2)
                + " lastFront=" + (s != null ? s.lastFront : null)
                + " sent=" + (s != null && s.link != null ? s.link.sent() : 0);
    }

    /** Re-evaluate now (e.g. after the tile was switched). */
    static void refresh() {
        InputRouterService s = Holder.instance;
        if (s != null) s.main.post(s.check);
    }

    @Override
    public void onCreate() {
        super.onCreate();
        Holder.instance = this;
    }

    // ---- keyboard ----

    @Override
    protected boolean onKeyEvent(KeyEvent e) {
        if (!forwarding || !fromExternal(e.getDevice())) return false;
        int scan = e.getScanCode();
        if (scan <= 0) return false;
        boolean down = e.getAction() == KeyEvent.ACTION_DOWN;
        if (down && e.getRepeatCount() > 0) return true;   // X repeats held keys itself
        link.send("k " + (scan + 8) + (down ? " 1" : " 0"));   // X keycode = evdev scancode + 8
        return true;
    }

    // ---- mouse (Android 14+: intercepted only while forwarding, see setForwarding) ----

    @Override
    public void onMotionEvent(MotionEvent e) {
        if (!forwarding) return;
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_HOVER_MOVE:
            case MotionEvent.ACTION_MOVE: {
                float dx = 0, dy = 0;
                for (int i = 0; i < e.getHistorySize(); i++) {
                    dx += e.getHistoricalAxisValue(MotionEvent.AXIS_RELATIVE_X, i);
                    dy += e.getHistoricalAxisValue(MotionEvent.AXIS_RELATIVE_Y, i);
                }
                dx += e.getAxisValue(MotionEvent.AXIS_RELATIVE_X);
                dy += e.getAxisValue(MotionEvent.AXIS_RELATIVE_Y);
                float speed = Prefs.pointerSpeed(this);
                restX += dx * speed;
                restY += dy * speed;
                int ix = (int) restX, iy = (int) restY;
                restX -= ix;
                restY -= iy;
                if (ix != 0 || iy != 0) link.send("m " + ix + " " + iy);
                break;
            }
            case MotionEvent.ACTION_BUTTON_PRESS:
            case MotionEvent.ACTION_BUTTON_RELEASE: {
                int b = xButton(e.getActionButton());
                if (b > 0) {
                    link.send("b " + b + (e.getActionMasked() == MotionEvent.ACTION_BUTTON_PRESS ? " 1" : " 0"));
                }
                break;
            }
            case MotionEvent.ACTION_SCROLL: {
                clicks(e.getAxisValue(MotionEvent.AXIS_VSCROLL), 4, 5);
                clicks(e.getAxisValue(MotionEvent.AXIS_HSCROLL), 7, 6);
                break;
            }
            default:
                break;
        }
    }

    private void clicks(float amount, int positiveButton, int negativeButton) {
        int n = Math.round(Math.abs(amount));
        int b = amount > 0 ? positiveButton : negativeButton;
        for (int i = 0; i < n; i++) {
            link.send("b " + b + " 1");
            link.send("b " + b + " 0");
        }
    }

    private static int xButton(int android) {
        switch (android) {
            case MotionEvent.BUTTON_PRIMARY: return 1;
            case MotionEvent.BUTTON_TERTIARY: return 2;
            case MotionEvent.BUTTON_SECONDARY: return 3;
            case MotionEvent.BUTTON_BACK: return 8;
            case MotionEvent.BUTTON_FORWARD: return 9;
            default: return 0;
        }
    }

    private static boolean fromExternal(InputDevice d) {
        return d != null && !d.isVirtual() && (Build.VERSION.SDK_INT < 29 || d.isExternal());
    }

    // ---- deciding when to forward ----

    private void setForwarding(boolean on) {
        if (on == forwarding) return;
        forwarding = on;
        restX = restY = 0;
        if (Build.VERSION.SDK_INT >= 34) {
            AccessibilityServiceInfo info = getServiceInfo();
            info.setMotionEventSources(on ? InputDevice.SOURCE_MOUSE : 0);
            setServiceInfo(info);
        }
        Log.i(Screens.TAG, "keyboard/mouse forwarding to Linux " + (on ? "ON" : "off"));
    }

    // Static nested classes only: Termux's d8 crashes on inner/anonymous classes and lambdas.
    private static final class Holder {
        static InputRouterService instance;
    }

    private static final class Check implements Runnable {
        private final InputRouterService s;

        Check(InputRouterService s) {
            this.s = s;
        }

        @Override
        public void run() {
            int monitor = Screens.externalDisplay(s);
            boolean want = Prefs.monitorInput(s) && Prefs.token(s) != null && monitor >= 0;
            if (monitor >= 0) {
                SparseArray<List<AccessibilityWindowInfo>> all = s.getWindowsOnAllDisplays();
                s.lastFocused = focusedDisplay(all);
                s.lastFront = frontPackage(all.get(monitor));
                want = want && s.lastFocused == Display.DEFAULT_DISPLAY
                        && TERMUX_X11.equals(s.lastFront);
            }
            s.setForwarding(want);
        }

        private static int focusedDisplay(SparseArray<List<AccessibilityWindowInfo>> all) {
            for (int i = 0; i < all.size(); i++) {
                for (AccessibilityWindowInfo w : all.valueAt(i)) {
                    if (w.isFocused()) return all.keyAt(i);
                }
            }
            return -1;
        }

        private static String frontPackage(List<AccessibilityWindowInfo> windows) {
            if (windows == null) return null;
            AccessibilityWindowInfo top = null;
            for (AccessibilityWindowInfo w : windows) {
                if (w.getType() == AccessibilityWindowInfo.TYPE_APPLICATION
                        && (top == null || w.getLayer() > top.getLayer())) {
                    top = w;
                }
            }
            if (top == null) return null;
            AccessibilityNodeInfo root = top.getRoot();
            return root == null || root.getPackageName() == null ? null : root.getPackageName().toString();
        }
    }
}
