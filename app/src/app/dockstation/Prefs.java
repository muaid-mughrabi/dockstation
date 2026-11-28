package app.dockstation;

import android.content.Context;
import android.content.SharedPreferences;

/** The app's few settings. */
final class Prefs {
    private static final String FILE = "dockstation";
    private static final String MONITOR_INPUT = "monitor_input";
    private static final String TOKEN = "input_token";
    private static final String POINTER_SPEED = "pointer_speed";

    private Prefs() {}

    private static SharedPreferences p(Context c) {
        return c.getSharedPreferences(FILE, Context.MODE_PRIVATE);
    }

    /** Send the external keyboard/mouse to Linux while the phone has focus (default: on). */
    static boolean monitorInput(Context c) {
        return p(c).getBoolean(MONITOR_INPUT, true);
    }

    static void setMonitorInput(Context c, boolean on) {
        p(c).edit().putBoolean(MONITOR_INPUT, on).apply();
    }

    /** Shared secret for dockstation-input; handed over by dockstationd. Null until then. */
    static String token(Context c) {
        return p(c).getString(TOKEN, null);
    }

    static void setToken(Context c, String token) {
        p(c).edit().putString(TOKEN, token).apply();
    }

    /** Multiplier for forwarded mouse motion (Android reports raw device counts). */
    static float pointerSpeed(Context c) {
        return p(c).getFloat(POINTER_SPEED, 1.0f);
    }

    static void setPointerSpeed(Context c, float speed) {
        p(c).edit().putFloat(POINTER_SPEED, speed).apply();
    }
}
