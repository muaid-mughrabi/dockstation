package app.dockstation;

import android.app.Activity;
import android.os.Bundle;
import android.view.Display;

/**
 * The Dockstation icon (the app's only one).
 *   Tapped on the monitor (Android's desktop there): the Linux desktop on that monitor.
 *   Tapped on the phone with a monitor connected: Linux on the monitor, and the phone becomes its
 *   touchpad and keyboard. (If Android then puts the mouse on the phone, the app takes it and
 *   makes Termux:X11 show its pointer: InputRouterService.revealPointer.)
 *   Tapped on the phone without a monitor: Linux on the phone, started first if it was stopped.
 * Long-press shortcuts (res/xml/shortcuts.xml): Linux files, Linux desktop (ACTION_DESKTOP: on the
 * monitor if one is connected, else on the phone; no touchpad), Touchpad, Cast to TV (CastPickerActivity:
 * which TV; dockstationd then casts Linux there, termux/cast.sh, and shows Linux on the phone as
 * its touch screen).
 */
public final class LinuxActivity extends Activity {
    static final String ACTION_DESKTOP = "app.dockstation.DESKTOP";
    static final String ACTION_CAST = "app.dockstation.CAST";

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (ACTION_CAST.equals(getIntent().getAction())) {   // shortcuts pinned before 0.21
            startActivity(new android.content.Intent(this, CastPickerActivity.class));
            finish();
            return;
        }
        @SuppressWarnings("deprecation")
        int here = getWindowManager().getDefaultDisplay().getDisplayId();
        int external = here == Display.DEFAULT_DISPLAY ? Screens.externalDisplay(this) : here;
        if (external >= 0) {
            Screens.showLinux(this, external);
            boolean touchpad = here == Display.DEFAULT_DISPLAY && !ACTION_DESKTOP.equals(getIntent().getAction());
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
