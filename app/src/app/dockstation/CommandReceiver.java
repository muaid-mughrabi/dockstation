package app.dockstation;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

/**
 * Commands from dockstationd (Termux), sent with
 *   am broadcast -n app.dockstation/.CommandReceiver -a app.dockstation.COMMAND \
 *      --es cmd linux|android|home|touchpad [--ei display N] [--es token T]
 * "touchpad": open the phone's touchpad and keyboard for the monitor, but only when no physical
 * keyboard or mouse is connected (dockstationd sends it when a monitor is plugged in).
 * From termux/update.py, only with the token the app already has:
 *   update --es version V    "Update to V" in the long-press menu (empty: remove it)
 *   message --es text T      a short message (Toast)
 *   install --es url U --es sha256 H --es version V    the new app (Updates.install)
 * The display defaults to the connected external display.
 */
public final class CommandReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent intent) {
        String token = intent.getStringExtra("token");
        String known = Prefs.token(c);
        boolean trusted = token != null && token.equals(known);
        if (token != null && !token.equals(known)) {
            Prefs.setToken(c, token);   // shared secret for the keyboard/mouse receiver in Linux
            InputRouterService.refresh();
        }
        Screens.ensureInputService(c);   // dockstationd calls on every monitor connection
        String cmd = intent.getStringExtra("cmd");
        int display = intent.getIntExtra("display", Screens.externalDisplay(c));
        Log.i(Screens.TAG, "command " + cmd + " display " + display);
        if (cmd == null) {
            return;
        }
        switch (cmd) {
            case "linux":
                if (display >= 0) {
                    Screens.showLinux(c, display);
                    InputRouterService.ensureLinux(display);
                }
                break;
            case "android":
                if (display >= 0) Screens.showAndroid(c, display);
                break;
            case "status":
                // Readable with: adb shell am broadcast -n app.dockstation/.CommandReceiver \
                //   -a app.dockstation.COMMAND --es cmd status   (this phone hides app logs)
                setResultData(InputRouterService.status(c));
                break;
            case "home":
                Screens.phoneHome(c);
                break;
            case "touchpad":
                if (!Screens.hasExternalInput(c)) Screens.openTouchpad(c);
                break;
            case "update":
                if (trusted) Updates.setAvailable(c, intent.getStringExtra("version"));
                break;
            case "message":
                String text = intent.getStringExtra("text");
                if (trusted && text != null) Updates.toast(c.getApplicationContext(), text);
                break;
            case "install":
                if (trusted) {
                    Updates.setAvailable(c, null);
                    Updates.install(c, intent.getStringExtra("url"), intent.getStringExtra("sha256"),
                            intent.getStringExtra("version"));
                }
                break;
            default:
                Log.w(Screens.TAG, "unknown command " + cmd);
        }
    }
}
