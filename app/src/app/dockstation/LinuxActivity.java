package app.dockstation;

import android.app.Activity;
import android.os.Bundle;
import android.view.Display;

/**
 * The Dockstation icon (the app's only one).
 *   Tapped on the monitor (Android's desktop there): the Linux desktop on that monitor.
 *   Tapped on the phone with a monitor connected: Linux on the monitor; without a physical
 *   keyboard or mouse the phone also becomes its touchpad and keyboard (with a mouse it stays out
 *   of the way: opening it moved the focus, and with it Android's mouse, to the phone).
 *   Tapped on the phone without a monitor: Linux on the phone, started first if it was stopped.
 * Long-press shortcuts (res/xml/shortcuts.xml): Linux files, Linux desktop (ACTION_DESKTOP: on the
 * monitor if one is connected, else on the phone; no touchpad), Touchpad.
 */
public final class LinuxActivity extends Activity {
    static final String ACTION_DESKTOP = "app.dockstation.DESKTOP";

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        @SuppressWarnings("deprecation")
        int here = getWindowManager().getDefaultDisplay().getDisplayId();
        int external = here == Display.DEFAULT_DISPLAY ? Screens.externalDisplay(this) : here;
        if (external >= 0) {
            Screens.showLinux(this, external);
            boolean touchpad = here == Display.DEFAULT_DISPLAY && !ACTION_DESKTOP.equals(getIntent().getAction())
                    && !Screens.hasExternalInput(this);
            if (touchpad) Screens.openTouchpad(this);
        } else {
            // dockstationd starts the desktop if needed and shows it again once it runs;
            // Termux:X11 says "Not connected" until then.
            Requests.send(this, "linux");
            Screens.showLinux(this, Display.DEFAULT_DISPLAY);
        }
        finish();
    }
}
