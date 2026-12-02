package app.dockstation;

import android.app.Activity;
import android.graphics.Color;
import android.os.Bundle;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;

import java.util.HashMap;
import java.util.Map;

/**
 * "Touchpad" icon: the phone as touchpad and keyboard for Linux on the monitor, for when no
 * physical keyboard or mouse is connected (dockstationd also opens it then; see "touchpad" in
 * CommandReceiver). Everything goes to dockstation-input in Linux, like the external keyboard.
 * Ctrl, Alt and Super stay held until the next key, click or character (tap again to let go).
 * While a newer Dockstation release exists, an "Update to X" bar at the top installs it (Updates).
 */
public final class TouchpadActivity extends Activity {
    // X keycodes = Linux evdev codes + 8
    static final int ESC = 9, TAB = 23, CTRL = 37, ALT = 64, SUPER = 133, ENTER = 36, BACKSPACE = 22,
            DELETE = 119, LEFT = 113, UP = 111, RIGHT = 114, DOWN = 116, HOME = 110, END = 115,
            PAGE_UP = 112, PAGE_DOWN = 117;
    private static final int KEY_COLOR = 0xFF2C3648, HELD_COLOR = 0xFF3D7BD9;

    private InputLink link;
    private KeyCatcher catcher;
    private final Map<Integer, Button> modifiers = new HashMap<>();
    private final Map<Integer, Boolean> held = new HashMap<>();
    private Button update;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        link = new InputLink(this);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xFF121722);
        update = new Button(this);
        update.setAllCaps(false);
        update.setTextColor(Color.WHITE);
        update.setTextSize(15);
        update.setBackgroundColor(HELD_COLOR);
        update.setOnClickListener(new UpdateListener(this));
        update.setVisibility(View.GONE);
        LinearLayout.LayoutParams ulp = new LinearLayout.LayoutParams(-1, dp(48));
        ulp.setMargins(dp(2), dp(2), dp(2), dp(2));
        root.addView(update, ulp);
        root.addView(new TouchpadView(this), new LinearLayout.LayoutParams(-1, 0, 1));

        LinearLayout row1 = row(), row2 = row();
        addKey(row1, "Esc", ESC, false);
        addKey(row1, "Tab", TAB, false);
        addKey(row1, "Ctrl", CTRL, true);
        addKey(row1, "Alt", ALT, true);
        addKey(row1, "Super", SUPER, true);
        addKey(row1, "⌨", -1, false);
        addKey(row2, "Home", HOME, false);
        addKey(row2, "End", END, false);
        addKey(row2, "←", LEFT, false);
        addKey(row2, "↑", UP, false);
        addKey(row2, "↓", DOWN, false);
        addKey(row2, "→", RIGHT, false);
        root.addView(row1);
        root.addView(row2);

        catcher = new KeyCatcher(this);
        root.addView(catcher, new LinearLayout.LayoutParams(1, 1));
        setContentView(root);
    }

    @Override
    protected void onResume() {
        super.onResume();
        showUpdate();
    }

    /** The update bar, only while there is an update. */
    void showUpdate() {
        String v = Updates.available(this);
        update.setText(v != null ? "Update Dockstation to " + v : "");
        update.setVisibility(v != null ? View.VISIBLE : View.GONE);
    }

    void startUpdate() {
        Updates.request(this);
        update.setVisibility(View.GONE);
    }

    private LinearLayout row() {
        LinearLayout r = new LinearLayout(this);
        r.setOrientation(LinearLayout.HORIZONTAL);
        return r;
    }

    private void addKey(LinearLayout row, String label, int code, boolean modifier) {
        Button b = new Button(this);
        b.setText(label);
        b.setAllCaps(false);
        b.setTextColor(Color.WHITE);
        b.setTextSize(16);
        b.setGravity(Gravity.CENTER);
        b.setBackgroundColor(KEY_COLOR);
        b.setOnClickListener(new KeyListener(this, code, modifier));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(52), 1);
        lp.setMargins(dp(2), dp(2), dp(2), dp(2));
        row.addView(b, lp);
        if (modifier) modifiers.put(code, b);
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    void send(String line) {
        link.send(line);
    }

    /** A key of the key row: modifiers toggle, the keyboard key shows Android's keyboard. */
    void tapKey(int code, boolean modifier) {
        if (code < 0) {
            catcher.toggleKeyboard();
        } else if (modifier) {
            boolean on = !Boolean.TRUE.equals(held.get(code));
            held.put(code, on);
            send("k " + code + (on ? " 1" : " 0"));
            modifiers.get(code).setBackgroundColor(on ? HELD_COLOR : KEY_COLOR);
        } else {
            key(code);
        }
    }

    void key(int code) {
        send("k " + code + " 1");
        send("k " + code + " 0");
        afterKey();
    }

    void text(String s) {
        if (s.isEmpty()) return;
        String[] lines = s.replace("\r", "").split("\n", -1);
        for (int i = 0; i < lines.length; i++) {
            if (i > 0) key(ENTER);
            if (!lines[i].isEmpty()) send("t " + lines[i]);
        }
        afterKey();
    }

    /** Let go of held modifiers after one key, click or character (as on a phone keyboard). */
    void afterKey() {
        for (Map.Entry<Integer, Boolean> e : held.entrySet()) {
            if (e.getValue()) {
                send("k " + e.getKey() + " 0");
                e.setValue(false);
                modifiers.get(e.getKey()).setBackgroundColor(KEY_COLOR);
            }
        }
    }

    /** Keys the on-screen keyboard sends as key events (Backspace, Enter, ...). */
    boolean androidKey(KeyEvent e, boolean down) {
        int x;
        switch (e.getKeyCode()) {
            case KeyEvent.KEYCODE_DEL: x = BACKSPACE; break;
            case KeyEvent.KEYCODE_FORWARD_DEL: x = DELETE; break;
            case KeyEvent.KEYCODE_ENTER:
            case KeyEvent.KEYCODE_NUMPAD_ENTER: x = ENTER; break;
            case KeyEvent.KEYCODE_TAB: x = TAB; break;
            case KeyEvent.KEYCODE_ESCAPE: x = ESC; break;
            case KeyEvent.KEYCODE_DPAD_LEFT: x = LEFT; break;
            case KeyEvent.KEYCODE_DPAD_RIGHT: x = RIGHT; break;
            case KeyEvent.KEYCODE_DPAD_UP: x = UP; break;
            case KeyEvent.KEYCODE_DPAD_DOWN: x = DOWN; break;
            case KeyEvent.KEYCODE_MOVE_HOME: x = HOME; break;
            case KeyEvent.KEYCODE_MOVE_END: x = END; break;
            case KeyEvent.KEYCODE_PAGE_UP: x = PAGE_UP; break;
            case KeyEvent.KEYCODE_PAGE_DOWN: x = PAGE_DOWN; break;
            case KeyEvent.KEYCODE_BACK: return false;   // leaves the touchpad
            default:
                int ch = e.getUnicodeChar();
                if (ch == 0) return false;
                if (down) text(new String(Character.toChars(ch)));
                return true;
        }
        if (down) key(x);
        return true;
    }

    @Override
    protected void onDestroy() {
        afterKey();
        link.close();
        super.onDestroy();
    }

    private static final class UpdateListener implements View.OnClickListener {
        private final TouchpadActivity owner;

        UpdateListener(TouchpadActivity owner) {
            this.owner = owner;
        }

        @Override
        public void onClick(View v) {
            owner.startUpdate();
        }
    }

    private static final class KeyListener implements View.OnClickListener {
        private final TouchpadActivity owner;
        private final int code;
        private final boolean modifier;

        KeyListener(TouchpadActivity owner, int code, boolean modifier) {
            this.owner = owner;
            this.code = code;
            this.modifier = modifier;
        }

        @Override
        public void onClick(View v) {
            owner.tapKey(code, modifier);
        }
    }
}
