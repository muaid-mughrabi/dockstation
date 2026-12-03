package app.dockstation;

import android.content.Context;
import android.util.Log;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;

/**
 * Requests to dockstationd in Termux, through termux/request.py on 127.0.0.1:47813: the app's
 * only way to ask Termux for something (the Play Store Termux takes no commands from apps).
 * One line "token command", authenticated with the token dockstationd handed over.
 */
final class Requests {
    private static final int PORT = 47813;

    private Requests() {
    }

    /** dockstationd's answer ("ok", "ok start", "no", ...; null if Termux did not answer). */
    interface Reply {
        void onReply(String reply);
    }

    /** Sends in the background; failures are only logged (Termux not running, no token yet). */
    static void send(Context c, String command) {
        send(c, command, null);
    }

    static void send(Context c, String command, Reply reply) {
        String token = Prefs.token(c);
        if (token == null) {
            Log.w(Screens.TAG, "request " + command + ": no token yet");
            if (reply != null) reply.onReply(null);
            return;
        }
        new Thread(new Sender(token + " " + command, reply), "dockstation-request").start();
    }

    private static final class Sender implements Runnable {
        private final String line;
        private final Reply reply;

        Sender(String line, Reply reply) {
            this.line = line;
            this.reply = reply;
        }

        @Override
        public void run() {
            try (Socket s = new Socket()) {
                s.connect(new InetSocketAddress("127.0.0.1", PORT), 1000);
                s.setSoTimeout(20000);   // "casts" looks for Chromecasts first (~2 s)
                OutputStream out = s.getOutputStream();
                out.write((line + "\n").getBytes(StandardCharsets.UTF_8));
                out.flush();
                // The whole answer (request.py closes the connection after it; a list may be long).
                java.io.ByteArrayOutputStream all = new java.io.ByteArrayOutputStream();
                byte[] buffer = new byte[1024];
                InputStream in = s.getInputStream();
                int n;
                while (all.size() < 16384 && (n = in.read(buffer)) > 0) all.write(buffer, 0, n);
                String answer = all.size() > 0 ? new String(all.toByteArray(), StandardCharsets.UTF_8).trim() : null;
                Log.i(Screens.TAG, "request: " + (answer != null ? answer : "no reply"));
                if (reply != null) reply.onReply(answer);
            } catch (IOException e) {
                Log.w(Screens.TAG, "request failed: " + e);
                if (reply != null) reply.onReply(null);
            }
        }
    }
}
