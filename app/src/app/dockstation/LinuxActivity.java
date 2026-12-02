package app.dockstation;

import android.app.Activity;
import android.content.Context;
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
 * monitor if one is connected, else on the phone; no touchpad), Touchpad, Cast to TV (ACTION_CAST:
 * dockstationd starts or stops casting Linux to a Chromecast, termux/cast.sh, and shows Linux on
 * the phone as its touch screen). "Update to X" (Updates.ACTION_UPDATE; only while there is an
 * update): dockstationd installs it (termux/update.py), and Android then asks to update the app.
 */
public final class LinuxActivity extends Activity {
    static final String ACTION_DESKTOP = "app.dockstation.DESKTOP";
    static final String ACTION_CAST = "app.dockstation.CAST";

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (ACTION_CAST.equals(getIntent().getAction())) {
            Requests.send(this, "cast", new ReplyToast(getApplicationContext(), "Looking for the TV…", "Casting stopped"));
            finish();
            return;
        }
        if (Updates.ACTION_UPDATE.equals(getIntent().getAction())) {
            Requests.send(this, "update", new ReplyToast(getApplicationContext(), "Updating Dockstation…", null));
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

    /** What dockstationd answered (see termux/request.py), as a short message: "ok" / "ok start"
     *  -> onStart, "ok stop" -> onStop. */
    private static final class ReplyToast implements Requests.Reply {
        private final Context context;
        private final String onStart;
        private final String onStop;

        ReplyToast(Context context, String onStart, String onStop) {
            this.context = context;
            this.onStart = onStart;
            this.onStop = onStop;
        }

        @Override
        public void onReply(String reply) {
            String text = "Dockstation is not running in Termux";
            if ("ok stop".equals(reply) && onStop != null) {
                text = onStop;
            } else if (reply != null && reply.startsWith("ok")) {
                text = onStart;
            }
            Updates.toast(context, text);
        }
    }
}
