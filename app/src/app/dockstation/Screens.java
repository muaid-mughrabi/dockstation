package app.dockstation;

import android.app.ActivityOptions;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.graphics.Rect;
import android.hardware.display.DisplayManager;
import android.os.Bundle;
import android.provider.Settings;
import android.util.DisplayMetrics;
import android.util.Log;
import android.view.Display;

import java.util.List;

/** Opens things on a given display. Only an app may do this; Termux's shell may not. */
final class Screens {
    static final String TAG = "Dockstation";
    static final ComponentName TERMUX_X11 =
            new ComponentName("com.termux.x11", "com.termux.x11.MainActivity");
    static final ComponentName TERMUX =
            new ComponentName("com.termux", "com.termux.app.TermuxActivity");
    private static final int WINDOWING_MODE_FULLSCREEN = 1;

    private Screens() {}

    /** First external (presentation, non-private) display, or -1 if none is connected. */
    static int externalDisplay(Context c) {
        DisplayManager dm = (DisplayManager) c.getSystemService(Context.DISPLAY_SERVICE);
        for (Display d : dm.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION)) {
            if (d.getDisplayId() != Display.DEFAULT_DISPLAY
                    && (d.getFlags() & Display.FLAG_PRIVATE) == 0) {
                return d.getDisplayId();
            }
        }
        return -1;
    }

    /** A physical keyboard (with letters), mouse or touchpad is connected (USB or Bluetooth). */
    static boolean hasExternalInput(Context c) {
        android.hardware.input.InputManager im =
                (android.hardware.input.InputManager) c.getSystemService(Context.INPUT_SERVICE);
        for (int id : im.getInputDeviceIds()) {
            android.view.InputDevice d = im.getInputDevice(id);
            if (d == null || !d.isExternal()) continue;
            if (d.supportsSource(android.view.InputDevice.SOURCE_MOUSE)
                    || d.supportsSource(android.view.InputDevice.SOURCE_TOUCHPAD)
                    || d.getKeyboardType() == android.view.InputDevice.KEYBOARD_TYPE_ALPHABETIC) {
                return true;
            }
        }
        return false;
    }

    /** The phone as touchpad and keyboard for the monitor (TouchpadActivity), on the phone screen. */
    static void openTouchpad(Context c) {
        Intent i = new Intent(c, TouchpadActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        start(c, i, Display.DEFAULT_DISPLAY, false);
    }

    /** Show the Linux desktop (Termux:X11) full screen on the display. */
    static void showLinux(Context c, int displayId) {
        Intent i = new Intent(Intent.ACTION_MAIN).setComponent(TERMUX_X11)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_REORDER_TO_FRONT);
        start(c, i, displayId, true);
    }

    /**
     * Bring whatever is in front on the display ({@code frontPackage}; null = unknown, Linux
     * assumed) to the front again. Moves Android's mouse to that display; keyboard focus stays.
     */
    static void bringFrontAppForward(Context c, int displayId, String frontPackage) {
        if (frontPackage == null || TERMUX_X11.getPackageName().equals(frontPackage)) {
            showLinux(c, displayId);
            return;
        }
        Intent home = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_SECONDARY_HOME);
        List<ResolveInfo> homes = c.getPackageManager().queryIntentActivities(home, 0);
        if (!homes.isEmpty() && frontPackage.equals(homes.get(0).activityInfo.packageName)) {
            showAndroid(c, displayId);
            return;
        }
        Intent i = c.getPackageManager().getLaunchIntentForPackage(frontPackage);
        if (i == null) {
            showLinux(c, displayId);
            return;
        }
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_REORDER_TO_FRONT);
        start(c, i, displayId, false);
    }

    /** Show Android's own desktop (the secondary-display launcher) on the display. */
    static void showAndroid(Context c, int displayId) {
        Intent i = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_SECONDARY_HOME);
        List<ResolveInfo> found = c.getPackageManager().queryIntentActivities(i, 0);
        if (found.isEmpty()) {
            Log.w(TAG, "no secondary home activity found");
            return;
        }
        ResolveInfo r = found.get(0);
        i.setComponent(new ComponentName(r.activityInfo.packageName, r.activityInfo.name))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        start(c, i, displayId, false);
    }

    /**
     * Put the app's accessibility service (keyboard forwarding, mouse takeover) back on Android's
     * list if it is missing. Android removes an app's accessibility service when the app is
     * force-stopped, which some phones' battery cleaners do on their own (RedMagic/ZTE). Needs
     * WRITE_SECURE_SETTINGS, granted once over adb by android/install-app.sh; without it, nothing.
     */
    static void ensureInputService(Context c) {
        if (c.checkSelfPermission("android.permission.WRITE_SECURE_SETTINGS") != PackageManager.PERMISSION_GRANTED) {
            return;
        }
        ComponentName me = new ComponentName(c, InputRouterService.class);
        android.content.ContentResolver r = c.getContentResolver();
        String list = Settings.Secure.getString(r, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES);
        if (list != null) {
            for (String entry : list.split(":")) {
                if (me.equals(ComponentName.unflattenFromString(entry))) return;
            }
        }
        String updated = list == null || list.isEmpty() ? me.flattenToString() : list + ":" + me.flattenToString();
        try {
            Settings.Secure.putString(r, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES, updated);
            Settings.Secure.putInt(r, Settings.Secure.ACCESSIBILITY_ENABLED, 1);
            Log.i(TAG, "input service was switched off (app force-stopped?): switched it on again");
        } catch (SecurityException e) {
            Log.w(TAG, "cannot re-enable the input service: " + e);
        }
    }

    /** Go to the phone's home screen. */
    static void phoneHome(Context c) {
        Intent i = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        start(c, i, Display.DEFAULT_DISPLAY, false);
    }

    /** Open Termux on the phone; its shell start-up launches dockstationd if it isn't running. */
    static void openTermux(Context c) {
        Intent i = new Intent(Intent.ACTION_MAIN).setComponent(TERMUX)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        start(c, i, Display.DEFAULT_DISPLAY, false);
    }

    private static void start(Context c, Intent i, int displayId, boolean fullscreen) {
        ActivityOptions o = ActivityOptions.makeBasic();
        if (displayId >= 0) {
            o.setLaunchDisplayId(displayId);
        }
        if (fullscreen && !setFullscreen(o) && displayId >= 0) {
            // Fallback: a freeform window covering the whole display.
            o.setLaunchBounds(fullBounds(c, displayId));
        }
        Bundle b = o.toBundle();
        try {
            c.startActivity(i, b);
            Log.i(TAG, "started " + i.getComponent() + " on display " + displayId);
        } catch (RuntimeException e) {
            Log.e(TAG, "could not start " + i + " on display " + displayId, e);
        }
    }

    /** ActivityOptions.setLaunchWindowingMode is hidden API; use it when Android allows. */
    private static boolean setFullscreen(ActivityOptions o) {
        try {
            ActivityOptions.class.getMethod("setLaunchWindowingMode", int.class)
                    .invoke(o, WINDOWING_MODE_FULLSCREEN);
            return true;
        } catch (ReflectiveOperationException | RuntimeException e) {
            Log.w(TAG, "fullscreen launch not allowed, using full-size bounds: " + e);
            return false;
        }
    }

    private static Rect fullBounds(Context c, int displayId) {
        DisplayManager dm = (DisplayManager) c.getSystemService(Context.DISPLAY_SERVICE);
        Display d = dm.getDisplay(displayId);
        DisplayMetrics m = new DisplayMetrics();
        if (d != null) {
            d.getRealMetrics(m);
        }
        return new Rect(0, 0, m.widthPixels, m.heightPixels);
    }
}
