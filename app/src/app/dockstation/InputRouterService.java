package app.dockstation;

import android.accessibilityservice.AccessibilityService;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.util.SparseArray;
import android.view.Display;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityWindowInfo;

import java.util.List;

/**
 * Keeps the external keyboard on the Linux desktop while you use the phone.
 *
 * Android sends keys to whichever display has focus, and touching the phone gives it focus. While
 * the Linux desktop is in front on the monitor but the phone has focus, this service takes key
 * events from external keyboards and sends them straight into Linux (dockstation-input, XTest).
 * The phone keeps its focus, so touch and its on-screen keyboard work normally. When the monitor
 * has focus, keys take Android's normal path to Termux:X11.
 *
 * The mouse is not touched: Android keeps it on the monitor, where it reaches Termux:X11 directly
 * (which hides Android's arrow and draws Linux's cursor). Intercepting it as well showed two
 * cursors — Android still drew its own arrow for the intercepted mouse.
 *
 * On/off: "Monitor input" quick-settings tile ({@link Prefs#monitorInput}).
 */
public final class InputRouterService extends AccessibilityService {
    private static final String TERMUX_X11 = "com.termux.x11";
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable check = new Check(this);
    private InputLink link;
    private boolean forwarding;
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

    private static boolean fromExternal(InputDevice d) {
        return d != null && !d.isVirtual() && (Build.VERSION.SDK_INT < 29 || d.isExternal());
    }

    // ---- deciding when to forward ----

    private void setForwarding(boolean on) {
        if (on == forwarding) return;
        forwarding = on;
        Log.i(Screens.TAG, "keyboard forwarding to Linux " + (on ? "ON" : "off"));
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
