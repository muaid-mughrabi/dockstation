package app.dockstation;

import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageInstaller;
import android.content.pm.ShortcutInfo;
import android.content.pm.ShortcutManager;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.widget.Toast;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Collections;

/**
 * Updates (termux/update.py does the work; the app only shows and installs):
 *   "Update to X" in the icon's long-press menu while a newer release exists (a dynamic shortcut,
 *   set and removed by update.py through CommandReceiver; nothing else is shown);
 *   the new app itself: downloaded from this project's GitHub releases, checked against the
 *   SHA-256 GitHub lists, and handed to Android's installer, which asks "Update this app?".
 */
final class Updates {
    static final String ACTION_UPDATE = "app.dockstation.UPDATE";
    private static final String SHORTCUT = "update";
    private static final String DOWNLOADS = "https://github.com/muaid-mughrabi/dockstation/releases/download/";

    private Updates() {
    }

    /** The menu entry; version null or empty: no update, no entry. */
    static void setAvailable(Context c, String version) {
        ShortcutManager sm = c.getSystemService(ShortcutManager.class);
        if (sm == null) return;
        if (version == null || version.isEmpty()) {
            sm.removeDynamicShortcuts(Collections.singletonList(SHORTCUT));
            return;
        }
        Intent intent = new Intent(ACTION_UPDATE).setClass(c, LinuxActivity.class);
        ShortcutInfo s = new ShortcutInfo.Builder(c, SHORTCUT)
                .setShortLabel("Update to " + version)
                .setLongLabel("Update Dockstation to " + version)
                .setIcon(Icon.createWithResource(c, R.drawable.ic_update))
                .setIntent(intent)
                .setRank(0)
                .build();
        sm.setDynamicShortcuts(Collections.singletonList(s));
    }

    /** Newer than this app (versionName "0.19" vs "0.20")? */
    static boolean isNewer(Context c, String version) {
        try {
            String mine = c.getPackageManager().getPackageInfo(c.getPackageName(), 0).versionName;
            return compare(version, mine) > 0;
        } catch (Exception e) {
            return false;
        }
    }

    static int compare(String a, String b) {
        String[] x = a.split("\\."), y = b.split("\\.");
        for (int i = 0; i < Math.max(x.length, y.length); i++) {
            int p = i < x.length ? parse(x[i]) : 0, q = i < y.length ? parse(y[i]) : 0;
            if (p != q) return p < q ? -1 : 1;
        }
        return 0;
    }

    private static int parse(String s) {
        try {
            return Integer.parseInt(s.replaceAll("[^0-9]", ""));
        } catch (NumberFormatException e) {
            return 0;
        }
    }

    /** Downloads, checks and installs the release APK (in the background). */
    static void install(Context c, String url, String sha256, String version) {
        if (url == null || !url.startsWith(DOWNLOADS) || sha256 == null || !sha256.matches("[0-9a-f]{64}")
                || version == null) {
            Log.w(Screens.TAG, "install: refused " + url);
            return;
        }
        if (!isNewer(c, version)) {
            Log.i(Screens.TAG, "install: the app is already " + version + " or newer");
            return;
        }
        new Thread(new Installer(c.getApplicationContext(), url, sha256), "dockstation-update").start();
    }

    private static final class Installer implements Runnable {
        private final Context c;
        private final String url;
        private final String sha256;

        Installer(Context c, String url, String sha256) {
            this.c = c;
            this.url = url;
            this.sha256 = sha256;
        }

        @Override
        public void run() {
            File apk = new File(c.getCacheDir(), "update.apk");
            try {
                if (!sha256.equals(download(url, apk))) throw new IOException("checksum mismatch");
                PackageInfo info = c.getPackageManager().getPackageArchiveInfo(apk.getPath(), 0);
                PackageInfo mine = c.getPackageManager().getPackageInfo(c.getPackageName(), 0);
                if (info == null || !c.getPackageName().equals(info.packageName)
                        || info.getLongVersionCode() <= mine.getLongVersionCode()) {
                    throw new IOException("not a newer Dockstation app");
                }
                PackageInstaller installer = c.getPackageManager().getPackageInstaller();
                PackageInstaller.SessionParams params =
                        new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
                params.setAppPackageName(c.getPackageName());
                int id = installer.createSession(params);
                try (PackageInstaller.Session session = installer.openSession(id)) {
                    try (InputStream in = new FileInputStream(apk);
                         OutputStream out = session.openWrite("dockstation.apk", 0, apk.length())) {
                        copy(in, out, null);
                        session.fsync(out);
                    }
                    Intent done = new Intent(c, InstallStatusReceiver.class);
                    int flags = PendingIntent.FLAG_UPDATE_CURRENT
                            | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0);
                    session.commit(PendingIntent.getBroadcast(c, id, done, flags).getIntentSender());
                }
                Log.i(Screens.TAG, "install: handed to Android's installer");
            } catch (IOException | RuntimeException | java.security.GeneralSecurityException
                     | android.content.pm.PackageManager.NameNotFoundException e) {
                Log.w(Screens.TAG, "install failed: " + e);
                toast(c, "App update failed: " + e.getMessage());
            } finally {
                apk.delete();
            }
        }
    }

    /** Downloads url to file; returns its SHA-256 (hex). */
    private static String download(String url, File file) throws IOException, NoSuchAlgorithmException {
        HttpURLConnection conn = (HttpURLConnection) new URL(url).openConnection();
        conn.setConnectTimeout(20000);
        conn.setReadTimeout(30000);
        conn.setInstanceFollowRedirects(true);   // GitHub sends release files from another https host
        MessageDigest md = MessageDigest.getInstance("SHA-256");
        try (InputStream in = conn.getInputStream(); OutputStream out = new FileOutputStream(file)) {
            copy(in, out, md);
        } finally {
            conn.disconnect();
        }
        StringBuilder hex = new StringBuilder();
        for (byte b : md.digest()) hex.append(String.format("%02x", b));
        return hex.toString();
    }

    private static void copy(InputStream in, OutputStream out, MessageDigest md) throws IOException {
        byte[] buffer = new byte[65536];
        int n;
        while ((n = in.read(buffer)) > 0) {
            out.write(buffer, 0, n);
            if (md != null) md.update(buffer, 0, n);
        }
    }

    static void toast(Context c, String text) {
        new Handler(Looper.getMainLooper()).post(new Show(c, text));
    }

    private static final class Show implements Runnable {
        private final Context c;
        private final String text;

        Show(Context c, String text) {
            this.c = c;
            this.text = text;
        }

        @Override
        public void run() {
            Toast.makeText(c, text, Toast.LENGTH_LONG).show();
        }
    }
}
