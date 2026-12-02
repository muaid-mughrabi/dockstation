package app.dockstation;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.Handler;
import android.os.Looper;

/**
 * The Play Store build of Termux cannot be told to run a script by another app, but opening
 * it starts a shell whose start-up file launches dockstationd. So open Termux once after boot,
 * then return to the home screen.
 */
public final class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent intent) {
        if (Intent.ACTION_MY_PACKAGE_REPLACED.equals(intent.getAction())) {
            Screens.ensureInputService(c.getApplicationContext());   // updated (Updates)
            return;
        }
        if (!Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) {
            return;
        }
        Context app = c.getApplicationContext();
        Screens.ensureInputService(app);
        Screens.openTermux(app);
        new Handler(Looper.getMainLooper()).postDelayed(new GoHome(app, goAsync()), 4000);
    }

    // A named class, not a lambda or anonymous class: android.jar lacks LambdaMetafactory for
    // javac, and Termux's d8 crashes on anonymous classes compiled by javac 21.
    private static final class GoHome implements Runnable {
        private final Context app;
        private final PendingResult pending;

        GoHome(Context app, PendingResult pending) {
            this.app = app;
            this.pending = pending;
        }

        @Override
        public void run() {
            Screens.phoneHome(app);
            pending.finish();
        }
    }
}
