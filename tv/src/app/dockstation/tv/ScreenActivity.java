package app.dockstation.tv;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.Surface;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.TextView;

/**
 * Full-screen picture of the phone's Linux desktop. Keyboard and mouse plugged into the TV go to
 * Linux: keys by their scancode (exactly like a keyboard on the phone's monitor). The mouse:
 * the TV draws its own pointer (it moves without any network delay) and sends its position;
 * Linux's pointer is hidden in the picture. With "--es pointer capture" the TV instead captures
 * the mouse and Linux's pointer (in the picture, delayed) is used.
 *
 * The TV remote's Back button leaves. First setup (from a computer, android/install-tv.sh):
 *   am start -n app.dockstation.tv/.ScreenActivity --es key KEY [--es host PHONE_IP]
 *            [--ei width 1920 --ei height 1080] [--es pointer local|capture]
 */
public final class ScreenActivity extends Activity {
    static final String PREFS = "screen";

    private final Handler ui = new Handler(Looper.getMainLooper());
    private SurfaceView surface;
    private TextView status;
    private Link link;
    private int lastButtons;
    private boolean localPointer = true;
    private float restX, restY;

    @Override
    protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        // Ask the TV for its low-latency ("game") picture mode: no motion smoothing etc.
        getWindow().setPreferMinimalPostProcessing(true);
        remember(getIntent());

        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);
        surface = new SurfaceView(this);
        surface.setFocusable(true);
        surface.setFocusableInTouchMode(true);
        surface.getHolder().addCallback(new Surfaces(this));
        surface.setOnCapturedPointerListener(new CapturedPointer(this));
        root.addView(surface, new FrameLayout.LayoutParams(-1, -1));
        status = new TextView(this);
        status.setTextColor(Color.WHITE);
        status.setTextSize(22);
        status.setGravity(Gravity.CENTER);
        status.setPadding(64, 48, 64, 48);
        status.setBackgroundColor(0xCC1F3A5F);
        root.addView(status, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));
        setContentView(root);
        showStatus("Looking for the phone...");
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        remember(intent);
        if (link != null) {   // new settings: reconnect
            Surface s = link.surface;
            stopLink();
            startLink(s);
        }
    }

    private void remember(Intent intent) {
        SharedPreferences.Editor e = getSharedPreferences(PREFS, MODE_PRIVATE).edit();
        if (intent.hasExtra("key")) e.putString("key", intent.getStringExtra("key"));
        if (intent.hasExtra("host")) e.putString("host", intent.getStringExtra("host"));
        if (intent.hasExtra("width")) e.putInt("width", intent.getIntExtra("width", 1920));
        if (intent.hasExtra("height")) e.putInt("height", intent.getIntExtra("height", 1080));
        if (intent.hasExtra("pointer")) e.putString("pointer", intent.getStringExtra("pointer"));
        e.apply();
    }

    void startLink(Surface s) {
        SharedPreferences p = getSharedPreferences(PREFS, MODE_PRIVATE);
        localPointer = !"capture".equals(p.getString("pointer", "local"));
        link = new Link(this, s, p.getString("key", ""), p.getString("host", ""),
                p.getInt("width", 1920), p.getInt("height", 1080), localPointer);
        link.start();
    }

    void stopLink() {
        if (link != null) link.shutdown();
        link = null;
    }

    /** The phone that answered (saved so the next start is quicker). */
    void rememberHost(String host) {
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().putString("host", host).apply();
    }

    void showStatus(String text) {
        ui.post(new ShowStatus(this, text));
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) {
            surface.requestFocus();
            if (!localPointer) surface.requestPointerCapture();
        }
    }

    @Override
    protected void onDestroy() {
        stopLink();
        super.onDestroy();
    }

    // ---- keyboard ----

    @Override
    public boolean dispatchKeyEvent(KeyEvent e) {
        Link l = link;
        int scan = e.getScanCode();
        if (l == null || !l.streaming() || !isKeyboard(e.getDevice()) || scan <= 0) {
            return super.dispatchKeyEvent(e);   // TV remote: Back leaves, Home etc. as usual
        }
        int action = e.getAction();
        if (action == KeyEvent.ACTION_DOWN && e.getRepeatCount() == 0) {
            l.send("k " + (scan + 8) + " 1");   // X keycode = evdev scancode + 8
        } else if (action == KeyEvent.ACTION_UP) {
            l.send("k " + (scan + 8) + " 0");
        }
        return true;   // held keys: X repeats them itself
    }

    private static boolean isKeyboard(InputDevice d) {
        return d != null && !d.isVirtual() && d.getKeyboardType() == InputDevice.KEYBOARD_TYPE_ALPHABETIC;
    }

    // ---- mouse ----

    @Override
    public boolean onGenericMotionEvent(MotionEvent e) {
        // TV's own pointer (or no capture granted): hover, wheel, button changes; absolute position.
        if (e.isFromSource(InputDevice.SOURCE_MOUSE) && mouse(e, false)) return true;
        return super.onGenericMotionEvent(e);
    }

    @Override
    public boolean dispatchTouchEvent(MotionEvent e) {
        // A mouse with a button held arrives as touch events (drag). Consuming the event also
        // stops Android from turning a right click into "Back".
        if (e.isFromSource(InputDevice.SOURCE_MOUSE) && mouse(e, false)) return true;
        return super.dispatchTouchEvent(e);
    }

    boolean mouse(MotionEvent e, boolean relative) {
        Link l = link;
        if (l == null || !l.streaming()) return false;
        int action = e.getActionMasked();
        // Position first, so that a click lands where the pointer is.
        if (action == MotionEvent.ACTION_MOVE || action == MotionEvent.ACTION_HOVER_MOVE
                || action == MotionEvent.ACTION_DOWN || action == MotionEvent.ACTION_UP
                || action == MotionEvent.ACTION_BUTTON_PRESS || action == MotionEvent.ACTION_BUTTON_RELEASE) {
            if (relative) {
                float dx = e.getX(), dy = e.getY();
                for (int i = 0; i < e.getHistorySize(); i++) {
                    dx += e.getHistoricalX(i);
                    dy += e.getHistoricalY(i);
                }
                restX += dx;
                restY += dy;
                int ix = (int) restX, iy = (int) restY;
                restX -= ix;
                restY -= iy;
                if (ix != 0 || iy != 0) l.send("m " + ix + " " + iy);
            } else if (surface.getWidth() > 0 && surface.getHeight() > 0) {
                int x = (int) (e.getX() * l.width() / surface.getWidth());
                int y = (int) (e.getY() * l.height() / surface.getHeight());
                l.send("a " + Math.max(0, x) + " " + Math.max(0, y));
            }
        }
        int buttons = e.getButtonState();
        int changed = buttons ^ lastButtons;
        lastButtons = buttons;
        button(l, changed, buttons, MotionEvent.BUTTON_PRIMARY, 1);
        button(l, changed, buttons, MotionEvent.BUTTON_TERTIARY, 2);
        button(l, changed, buttons, MotionEvent.BUTTON_SECONDARY, 3);
        button(l, changed, buttons, MotionEvent.BUTTON_BACK, 8);
        button(l, changed, buttons, MotionEvent.BUTTON_FORWARD, 9);
        if (action == MotionEvent.ACTION_SCROLL) {
            clicks(l, e.getAxisValue(MotionEvent.AXIS_VSCROLL), 4, 5);
            clicks(l, e.getAxisValue(MotionEvent.AXIS_HSCROLL), 7, 6);
        }
        return true;
    }

    private static void button(Link l, int changed, int state, int bit, int xButton) {
        if ((changed & bit) != 0) l.send("b " + xButton + ((state & bit) != 0 ? " 1" : " 0"));
    }

    private static void clicks(Link l, float amount, int positive, int negative) {
        int n = Math.round(Math.abs(amount));
        int b = amount > 0 ? positive : negative;
        for (int i = 0; i < n; i++) {
            l.send("b " + b + " 1");
            l.send("b " + b + " 0");
        }
    }

    // Static nested classes only: the on-phone build's d8 crashes on inner/anonymous classes.

    private static final class CapturedPointer implements View.OnCapturedPointerListener {
        private final ScreenActivity a;

        CapturedPointer(ScreenActivity a) {
            this.a = a;
        }

        @Override
        public boolean onCapturedPointer(View view, MotionEvent e) {
            return a.mouse(e, true);
        }
    }

    private static final class Surfaces implements SurfaceHolder.Callback {
        private final ScreenActivity a;

        Surfaces(ScreenActivity a) {
            this.a = a;
        }

        @Override
        public void surfaceCreated(SurfaceHolder holder) {
            a.startLink(holder.getSurface());
        }

        @Override
        public void surfaceChanged(SurfaceHolder holder, int format, int width, int height) {}

        @Override
        public void surfaceDestroyed(SurfaceHolder holder) {
            a.stopLink();
        }
    }

    private static final class ShowStatus implements Runnable {
        private final ScreenActivity a;
        private final String text;

        ShowStatus(ScreenActivity a, String text) {
            this.a = a;
            this.text = text;
        }

        @Override
        public void run() {
            a.status.setText(text == null ? "" : text);
            a.status.setVisibility(text == null ? View.GONE : View.VISIBLE);
        }
    }
}
