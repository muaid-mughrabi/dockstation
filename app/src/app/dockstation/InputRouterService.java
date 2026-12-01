package app.dockstation;

import android.accessibilityservice.AccessibilityService;
import android.hardware.display.DisplayManager;
import android.hardware.input.InputManager;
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
 * Keeps the external keyboard on the Linux desktop while you use the phone.
 *
 * Android sends keys to whichever display has focus, and touching the phone gives it focus. While
 * the Linux desktop is in front on the monitor but the phone has focus, this service takes key
 * events from external keyboards and sends them straight into Linux (dockstation-input, XTest).
 * The phone keeps its focus, so touch and its on-screen keyboard work normally. When the monitor
 * has focus, keys take Android's normal path to Termux:X11.
 *
 * The mouse is never taken (that showed two cursors): Android keeps it on the monitor, where it
 * reaches Termux:X11 directly. When a monitor or mouse is connected, the monitor's front app is
 * brought forward so that Android assigns the mouse to the monitor (see scheduleMouseFix).
 *
 * On/off: "Monitor input" quick-settings tile ({@link Prefs#monitorInput}).
 */
public final class InputRouterService extends AccessibilityService implements MouseRouter.Host {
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
        mouse = new MouseRouter(this, this, link);   // keeps the mouse on Linux while docked
        audio = new AudioBridge(this);   // Linux's "Phone speaker" output
        main.postDelayed(audioWatchdog, 5000);
        devices = new Devices(this);
        getSystemService(InputManager.class).registerInputDeviceListener(devices, main);
        getSystemService(DisplayManager.class).registerDisplayListener(devices, main);
        main.post(check);
    }

    // ---- mouse: keep it on the monitor ----

    private Devices devices;
    private AudioBridge audio;
    private MouseRouter mouse;

    @Override
    public void onMotionEvent(MotionEvent e) {
        if (mouse != null) mouse.onMotionEvent(e);
    }

    @Override
    public boolean linuxOnMonitor() {
        return Screens.externalDisplay(this) >= 0 && TERMUX_X11.equals(lastFront);
    }

    @Override
    public int monitorDisplay() {
        return Screens.externalDisplay(this);
    }

    /**
     * Termux:X11 draws its pointer only after it got input itself. With the mouse taken (it is on
     * the phone, MouseRouter moves Linux's pointer through dockstation-input) it gets none, so the
     * monitor showed no pointer at all. One small swipe out and back on its view (trackpad mode
     * on the monitor: moves the pointer, no click) makes it show the pointer where it is.
     */
    @Override
    public void revealPointer() {
        int d = monitorDisplay();
        Display display = getSystemService(DisplayManager.class).getDisplay(d);
        if (display == null) return;
        android.util.DisplayMetrics m = new android.util.DisplayMetrics();
        display.getRealMetrics(m);
        float x = m.widthPixels / 2f, y = m.heightPixels / 2f;
        android.graphics.Path path = new android.graphics.Path();
        path.moveTo(x, y);
        path.lineTo(x + 80, y);
        path.lineTo(x, y);
        android.accessibilityservice.GestureDescription g = new android.accessibilityservice.GestureDescription.Builder()
                .addStroke(new android.accessibilityservice.GestureDescription.StrokeDescription(path, 0, 300))
                .setDisplayId(d)
                .build();
        boolean sent = dispatchGesture(g, new RevealResult(this), null);
        reveals++;
        revealLast = (sent ? "sent" : "refused") + "@" + d;
        Log.i(Screens.TAG, "reveal pointer on display " + d + ": " + sent);
    }

    // For "status": how many reveal swipes ran and what became of the last one.
    int reveals;
    volatile String revealLast = "-";

    private static final class RevealResult extends GestureResultCallback {
        private final InputRouterService s;

        RevealResult(InputRouterService s) {
            this.s = s;
        }

        @Override
        public void onCompleted(android.accessibilityservice.GestureDescription g) {
            s.revealLast = s.revealLast.replace("sent", "done");
        }

        @Override
        public void onCancelled(android.accessibilityservice.GestureDescription g) {
            s.revealLast = s.revealLast.replace("sent", "cancelled");
        }
    }
    private int mouseFixes;   // for "status"
    private final Runnable mouseFix = new MouseFix(this);

    // ---- Linux really in front after "linux"? ----

    private final Runnable linuxCheck = new LinuxCheck(this);
    private int linuxDisplay = -1, linuxTries, linuxRetries;

    /**
     * Shortly after Linux was asked onto the monitor, check that it really is in front there and
     * ask again if not. Right after a monitor (re)connects, Android sometimes leaves its own
     * launcher in front; dockstationd's size check cannot see that when Linux already has the
     * monitor's size. Not for the TV stream's virtual screen (not an external display).
     */
    static void ensureLinux(int display) {
        InputRouterService s = Holder.instance;
        if (s == null) return;
        s.linuxDisplay = display;
        s.linuxTries = 0;
        s.main.removeCallbacks(s.linuxCheck);
        s.main.postDelayed(s.linuxCheck, 2500);
        // Show the pointer right away instead of after the first mouse movement: the swipe also
        // makes Android move a mouse left on the phone to the monitor (recorded: ~3 s otherwise).
        s.revealTries = 0;
        s.revealRepeats = 0;
        s.main.removeCallbacks(s.reveal);
        s.main.postDelayed(s.reveal, 400);
    }

    private int revealTries, revealRepeats;
    private final Runnable reveal = new Reveal(this);

    /** Linux in front on the monitor (Termux:X11 needs a moment): reveal the pointer; else retry. */
    private static final class Reveal implements Runnable {
        private final InputRouterService s;

        Reveal(InputRouterService s) {
            this.s = s;
        }

        @Override
        public void run() {
            if (s.linuxOnMonitor()) {
                s.revealPointer();
                // Termux:X11 may still be moving to the monitor and rebuilding its view (a pointer
                // seen only after a phone rotation, which rebuilds it): repeat a little later.
                if (s.revealRepeats++ < 2) s.main.postDelayed(this, s.revealRepeats == 1 ? 1500 : 2500);
            } else if (++s.revealTries < 15) {
                s.main.postDelayed(this, 200);   // up to 3 s
            }
        }
    }

    private static final class LinuxCheck implements Runnable {
        private final InputRouterService s;

        LinuxCheck(InputRouterService s) {
            this.s = s;
        }

        @Override
        public void run() {
            s.check.run();   // refresh lastFront now
            int monitor = Screens.externalDisplay(s);
            if (monitor < 0 || monitor != s.linuxDisplay || TERMUX_X11.equals(s.lastFront)) return;
            if (++s.linuxTries > 3) {
                Log.w(Screens.TAG, "Linux still not in front on display " + monitor + ": giving up");
                return;
            }
            s.linuxRetries++;
            Log.i(Screens.TAG, "Linux not in front on display " + monitor + " (" + s.lastFront
                    + "): showing it again");
            Screens.showLinux(s, monitor);
            s.main.postDelayed(this, 2500);
        }
    }

    /**
     * Android gives a newly connected mouse to whichever screen has focus. The keyboard and mouse
     * usually hang off the monitor's USB hub, so after plugging in they appear a moment after the
     * monitor — often while the phone has focus. Shortly after a monitor or a mouse is connected,
     * bring the monitor's front app forward again: that puts Android's mouse on the monitor
     * without taking the phone's keyboard focus.
     */
    private final Runnable audioWatchdog = new AudioWatchdog(this);

    /** Every 5 s: restart the phone-speaker player if an Android audio call has it stuck. */
    private static final class AudioWatchdog implements Runnable {
        private final InputRouterService s;

        AudioWatchdog(InputRouterService s) {
            this.s = s;
        }

        @Override
        public void run() {
            if (s.audio != null) s.audio.restartIfStuck(5000);
            s.main.postDelayed(this, 5000);
        }
    }

    private void scheduleMouseFix() {
        main.removeCallbacks(mouseFix);
        main.removeCallbacks(audioWatchdog);
        if (audio != null) audio.stop();
        main.postDelayed(mouseFix, 1500);
    }

    private static final class MouseFix implements Runnable {
        private final InputRouterService s;

        MouseFix(InputRouterService s) {
            this.s = s;
        }

        @Override
        public void run() {
            // Not tied to the "Monitor input" tile: that switches keyboard forwarding only.
            int monitor = Screens.externalDisplay(s);
            if (monitor < 0) return;
            if (s.audio != null) s.audio.kick();   // phone-speaker player may be stuck after re-routing
            s.mouseFixes++;
            Log.i(Screens.TAG, "putting the mouse on display " + monitor);
            Screens.bringFrontAppForward(s, monitor, s.lastFront);
        }
    }

    private static final class Devices
            implements InputManager.InputDeviceListener, DisplayManager.DisplayListener {
        private final InputRouterService s;

        Devices(InputRouterService s) {
            this.s = s;
        }

        @Override
        public void onInputDeviceAdded(int id) {
            InputDevice d = InputDevice.getDevice(id);
            if (d != null && d.supportsSource(InputDevice.SOURCE_MOUSE) && fromExternal(d)) {
                s.scheduleMouseFix();
            }
        }

        @Override
        public void onInputDeviceRemoved(int id) {}

        @Override
        public void onInputDeviceChanged(int id) {}

        @Override
        public void onDisplayAdded(int displayId) {
            // Don't check whether it is the monitor yet: right after it appears Android has not
            // finished setting the display up. MouseFix runs 1.5 s later and looks then.
            if (displayId != Display.DEFAULT_DISPLAY) s.scheduleMouseFix();
        }

        @Override
        public void onDisplayRemoved(int displayId) {}

        @Override
        public void onDisplayChanged(int displayId) {}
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
        main.removeCallbacks(mouseFix);
        main.removeCallbacks(linuxCheck);
        if (devices != null) {
            getSystemService(InputManager.class).unregisterInputDeviceListener(devices);
            getSystemService(DisplayManager.class).unregisterDisplayListener(devices);
        }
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
                + " sent=" + (s != null && s.link != null ? s.link.sent() : 0)
                + " mouseFixes=" + (s != null ? s.mouseFixes : 0)
                + " linuxRetries=" + (s != null ? s.linuxRetries : 0)
                + " phoneSpeaker=" + (s != null && s.audio != null ? s.audio.status() : "off")
                + " mouse=" + (s != null && s.mouse != null ? s.mouse.status() : "off")
                + " reveal=" + (s != null ? s.reveals + "," + s.revealLast : "-");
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
            if (s.mouse != null) s.mouse.update();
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
