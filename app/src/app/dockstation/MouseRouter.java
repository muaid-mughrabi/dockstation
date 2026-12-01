package app.dockstation;

import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.AccessibilityServiceInfo;
import android.os.Build;
import android.util.Log;
import android.view.Display;
import android.view.InputDevice;
import android.view.MotionEvent;

import java.lang.reflect.Method;

/**
 * Keeps the mouse on the Linux desktop while a monitor is connected.
 *
 * Android assigns the mouse to one display ("pointer display") by rules apps cannot influence;
 * after re-plugging it often lands on the phone. This watches the mouse without taking it
 * (observe mode). When mouse events arrive on the phone while Linux is in front on the monitor,
 * it takes the mouse (take mode) and drives Linux's pointer directly via dockstation-input:
 * relative motion, buttons, wheel. Android's own arrow then stays on the phone screen, so the
 * monitor shows a single cursor. Back to observe mode when that no longer applies.
 *
 * Observing needs AccessibilityServiceInfo#setObservedMotionEventSources and the event's display
 * (InputEvent#getDisplayId): present on Android 15 but not in the public SDK, so via reflection.
 * Without them this stays off — taking the mouse while it is on the monitor would show two cursors.
 */
final class MouseRouter {
    interface Host {
        /** Linux is in front on a connected monitor. */
        boolean linuxOnMonitor();

        int monitorDisplay();

        /** Make Termux:X11 on the monitor draw its pointer (it does so only after input of its own). */
        void revealPointer();
    }

    private static final float SPEED = 1.0f;   // Android reports raw device counts

    private final AccessibilityService service;
    private final Host host;
    private final InputLink link;
    private Method setObserved;
    private Method getDisplayId;
    private boolean supported;
    private boolean taking;
    private float restX, restY;
    int takes;   // for "status"
    volatile String lastEvent = "-";   // source and display of the last mouse event seen

    MouseRouter(AccessibilityService service, Host host, InputLink link) {
        this.service = service;
        this.host = host;
        this.link = link;
        if (Build.VERSION.SDK_INT < 34) return;
        try {
            setObserved = AccessibilityServiceInfo.class.getMethod("setObservedMotionEventSources", int.class);
            getDisplayId = android.view.InputEvent.class.getMethod("getDisplayId");
            supported = true;
        } catch (ReflectiveOperationException | RuntimeException e) {
            Log.w(Screens.TAG, "mouse observing not available: " + e);
        }
        if (supported) observe();
    }

    String status() {
        return !supported ? "unsupported" : (taking ? "taken" : "watching") + ",takes=" + takes
                + ",last=" + lastEvent;
    }

    /** Re-check after window/display changes: stop taking the mouse when it no longer applies. */
    void update() {
        if (taking && !host.linuxOnMonitor()) observe();
    }

    void onMotionEvent(MotionEvent e) {
        if (!supported) return;
        lastEvent = "0x" + Integer.toHexString(e.getSource()) + "@" + displayOf(e);   // for "status"
        // Captured mouse (relative events): an app holds the mouse, normally Termux:X11 on the
        // monitor. Such events report display 0 although they are not on the phone; taking them
        // starved Termux:X11, which then drew no pointer at all. Leave them alone.
        if (e.isFromSource(InputDevice.SOURCE_MOUSE_RELATIVE)) {
            if (taking) observe();
            return;
        }
        int display = displayOf(e);
        if (!taking) {
            if (display == Display.DEFAULT_DISPLAY && host.linuxOnMonitor()) take();
            return;   // observed events reach apps anyway
        }
        if (!host.linuxOnMonitor() || display == host.monitorDisplay()) {
            observe();   // nothing to do here any more, or Android moved the mouse to the monitor
            return;
        }
        forward(e);
    }

    private void observe() {
        set(true);
        taking = false;
    }

    private void take() {
        set(false);
        taking = true;
        takes++;
        restX = restY = 0;
        host.revealPointer();
        Log.i(Screens.TAG, "mouse was on the phone: driving Linux's pointer directly");
    }

    /** observeOnly: events also reach apps; otherwise they are taken (consumed). */
    private void set(boolean observeOnly) {
        try {
            AccessibilityServiceInfo info = service.getServiceInfo();
            info.setMotionEventSources(InputDevice.SOURCE_MOUSE);
            setObserved.invoke(info, observeOnly ? InputDevice.SOURCE_MOUSE : 0);
            service.setServiceInfo(info);
        } catch (ReflectiveOperationException | RuntimeException e) {
            supported = false;
            taking = false;
            Log.w(Screens.TAG, "mouse observing failed: " + e);
            try {
                AccessibilityServiceInfo info = service.getServiceInfo();
                info.setMotionEventSources(0);
                service.setServiceInfo(info);
            } catch (RuntimeException ignored) {
            }
        }
    }

    private int displayOf(MotionEvent e) {
        try {
            return (Integer) getDisplayId.invoke(e);
        } catch (ReflectiveOperationException | RuntimeException ex) {
            return -1;
        }
    }

    private void forward(MotionEvent e) {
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
                restX += dx * SPEED;
                restY += dy * SPEED;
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
            case MotionEvent.ACTION_SCROLL:
                clicks(e.getAxisValue(MotionEvent.AXIS_VSCROLL), 4, 5);
                clicks(e.getAxisValue(MotionEvent.AXIS_HSCROLL), 7, 6);
                break;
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
}
