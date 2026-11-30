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

    /** Sends in the background; failures are only logged (Termux not running, no token yet). */
    static void send(Context c, String command) {
        String token = Prefs.token(c);
        if (token == null) {
            Log.w(Screens.TAG, "request " + command + ": no token yet");
            return;
        }
        new Thread(new Sender(token + " " + command), "dockstation-request").start();
    }

    private static final class Sender implements Runnable {
        private final String line;

        Sender(String line) {
            this.line = line;
        }

        @Override
        public void run() {
            try (Socket s = new Socket()) {
                s.connect(new InetSocketAddress("127.0.0.1", PORT), 1000);
                s.setSoTimeout(3000);
                OutputStream out = s.getOutputStream();
                out.write((line + "\n").getBytes(StandardCharsets.UTF_8));
                out.flush();
                byte[] reply = new byte[8];
                InputStream in = s.getInputStream();
                int n = in.read(reply);
                Log.i(Screens.TAG, "request: " + (n > 0 ? new String(reply, 0, n, StandardCharsets.UTF_8).trim() : "no reply"));
            } catch (IOException e) {
                Log.w(Screens.TAG, "request failed: " + e);
            }
        }
    }
}
