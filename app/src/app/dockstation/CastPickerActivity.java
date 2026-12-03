package app.dockstation;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.DialogInterface;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;

import java.util.ArrayList;
import java.util.List;

/**
 * "Cast to TV" (long-press menu): which TV? dockstationd's request listener looks for the
 * Chromecasts on the Wi-Fi ("casts", termux/request.py with cast.py; the last one used first) and
 * the person picks one ("cast <ip> <name>"). While casting, the same entry stops it.
 */
public final class CastPickerActivity extends Activity {
    private AlertDialog dialog;
    private final List<String> ips = new ArrayList<>();
    private final List<String> names = new ArrayList<>();

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        dialog = builder().setTitle("Cast to TV").setMessage("Looking for TVs on this Wi-Fi…")
                .setNegativeButton("Cancel", null).create();
        dialog.setOnDismissListener(new Finish(this));
        dialog.show();
        Requests.send(this, "casts", new Answer(this));
    }

    private AlertDialog.Builder builder() {
        return new AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert);
    }

    /** request.py's answer, on the main thread. */
    void onAnswer(String reply) {
        if (isFinishing()) return;
        if (reply == null || reply.equals("no")) {
            Updates.toast(getApplicationContext(), "Dockstation is not running in Termux");
            dialog.dismiss();
            return;
        }
        if (reply.startsWith("casting")) {   // the entry stops a cast
            Requests.send(this, "cast");
            Updates.toast(getApplicationContext(), "Casting stopped");
            dialog.dismiss();
            return;
        }
        String[] lines = reply.split("\n");
        for (int i = 1; i < lines.length; i++) {   // "found", then "<ip> <name>"
            String[] parts = lines[i].trim().split(" ", 2);
            if (parts[0].isEmpty()) continue;
            ips.add(parts[0]);
            names.add(parts.length > 1 ? parts[1] : parts[0]);
        }
        dialog.setOnDismissListener(null);
        dialog.dismiss();
        AlertDialog.Builder b = builder().setTitle("Cast to TV").setNegativeButton("Cancel", null);
        if (ips.isEmpty()) {
            b.setMessage("No TV found on this Wi-Fi. The phone and the Chromecast need to be on the same network.");
        } else {
            String[] labels = new String[names.size()];
            for (int i = 0; i < labels.length; i++) {
                labels[i] = names.get(i) + (names.indexOf(names.get(i)) != names.lastIndexOf(names.get(i))
                        ? "  (" + ips.get(i) + ")" : "");
            }
            b.setItems(labels, new Pick(this));
        }
        dialog = b.create();
        dialog.setOnDismissListener(new Finish(this));
        dialog.show();
    }

    void pick(int which) {
        String name = names.get(which);
        Requests.send(this, "cast " + ips.get(which) + " " + name);
        Updates.toast(getApplicationContext(), "Casting to " + name + "…");
    }

    @Override
    protected void onDestroy() {
        if (dialog != null) {
            dialog.setOnDismissListener(null);
            dialog.dismiss();
        }
        super.onDestroy();
    }

    private static final class Answer implements Requests.Reply, Runnable {
        private final CastPickerActivity owner;
        private String reply;

        Answer(CastPickerActivity owner) {
            this.owner = owner;
        }

        @Override
        public void onReply(String reply) {
            this.reply = reply;
            new Handler(Looper.getMainLooper()).post(this);
        }

        @Override
        public void run() {
            owner.onAnswer(reply);
        }
    }

    private static final class Pick implements DialogInterface.OnClickListener {
        private final CastPickerActivity owner;

        Pick(CastPickerActivity owner) {
            this.owner = owner;
        }

        @Override
        public void onClick(DialogInterface d, int which) {
            owner.pick(which);
        }
    }

    private static final class Finish implements DialogInterface.OnDismissListener {
        private final Activity owner;

        Finish(Activity owner) {
            this.owner = owner;
        }

        @Override
        public void onDismiss(DialogInterface d) {
            owner.finish();
        }
    }
}
