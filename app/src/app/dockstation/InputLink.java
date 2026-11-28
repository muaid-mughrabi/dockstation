package app.dockstation;

import android.content.Context;
import android.os.Handler;
import android.os.HandlerThread;
import android.util.Log;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;

/**
 * Line-based connection to dockstation-input (in Debian, 127.0.0.1:47811), on its own thread.
 * Connects lazily, authenticates with the token dockstationd handed over, reconnects after errors.
 */
final class InputLink {
    private static final int PORT = 47811;
    private final Context context;
    private final HandlerThread thread = new HandlerThread("dockstation-input");
    private final Handler handler;
    private Socket socket;
    private OutputStream out;
    private long retryAfter;
    private volatile long sent;   // events delivered, for "status"

    InputLink(Context context) {
        this.context = context.getApplicationContext();
        thread.start();
        handler = new Handler(thread.getLooper());
    }

    void send(String line) {
        handler.post(new Send(this, line));
    }

    long sent() {
        return sent;
    }

    void close() {
        handler.post(new Close(this));
        thread.quitSafely();
    }

    private void write(String line) {
        try {
            if (out == null) {
                if (System.currentTimeMillis() < retryAfter) return;   // receiver down: drop events
                connect();
            }
            out.write((line + "\n").getBytes(StandardCharsets.UTF_8));
            out.flush();
            sent++;
        } catch (IOException e) {
            Log.w(Screens.TAG, "input link: " + e);
            disconnect();
            retryAfter = System.currentTimeMillis() + 2000;
        }
    }

    private void connect() throws IOException {
        String token = Prefs.token(context);
        if (token == null) throw new IOException("no token yet");
        Socket s = new Socket();
        s.setTcpNoDelay(true);
        s.connect(new InetSocketAddress("127.0.0.1", PORT), 1000);
        socket = s;
        out = s.getOutputStream();
        out.write(("auth " + token + "\n").getBytes(StandardCharsets.UTF_8));
        Log.i(Screens.TAG, "input link connected");
    }

    private void disconnect() {
        try {
            if (socket != null) socket.close();
        } catch (IOException ignored) {
        }
        socket = null;
        out = null;
    }

    private static final class Send implements Runnable {
        private final InputLink link;
        private final String line;

        Send(InputLink link, String line) {
            this.link = link;
            this.line = line;
        }

        @Override
        public void run() {
            link.write(line);
        }
    }

    private static final class Close implements Runnable {
        private final InputLink link;

        Close(InputLink link) {
            this.link = link;
        }

        @Override
        public void run() {
            link.disconnect();
        }
    }
}
