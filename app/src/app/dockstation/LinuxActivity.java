package app.dockstation;

import android.app.Activity;
import android.os.Bundle;
import android.view.Display;

/**
 * "Linux Desktop" icon. Tapped on the monitor (Android's desktop there): show the Linux
 * desktop on that monitor. Tapped on the phone: show it on the monitor if one is connected,
 * otherwise on the phone.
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
        Screens.showLinux(this, target);
        finish();
    }
}
