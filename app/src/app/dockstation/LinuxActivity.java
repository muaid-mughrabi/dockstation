package app.dockstation;

import android.app.Activity;
import android.os.Bundle;
import android.view.Display;

/**
 * "Linux Desktop" icon. Tapped on the monitor (Android's desktop there): show the Linux
 * desktop on that monitor. Tapped on the phone: show it on the monitor if one is connected,
 * otherwise on the phone, after asking dockstationd to start it (it stops an unused desktop).
 */
public final class LinuxActivity extends Activity {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        @SuppressWarnings("deprecation")
        int here = getWindowManager().getDefaultDisplay().getDisplayId();
        int target = here;
        if (here == Display.DEFAULT_DISPLAY) {
            int external = Screens.externalDisplay(this);
            if (external >= 0) target = external;
        }
        // On the phone: dockstationd starts the desktop if needed and shows it again once it runs;
        // Termux:X11 says "Not connected" until then.
        if (target == Display.DEFAULT_DISPLAY) Requests.send(this, "linux");
        Screens.showLinux(this, target);
        finish();
    }
}
