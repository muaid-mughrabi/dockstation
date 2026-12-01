package app.dockstation;

import android.view.KeyEvent;
import android.view.View;
import android.view.inputmethod.BaseInputConnection;

/**
 * The on-screen keyboard's connection: committed text goes to Linux as text. Text a keyboard is
 * still composing (some keyboards and languages compose even without suggestions) is typed as it
 * changes and corrected with Backspace.
 */
final class KeyConnection extends BaseInputConnection {
    private final TouchpadActivity owner;
    private String composing = "";

    KeyConnection(View view, TouchpadActivity owner) {
        super(view, false);
        this.owner = owner;
    }

    @Override
    public boolean commitText(CharSequence text, int newCursorPosition) {
        replaceComposing(text.toString());
        composing = "";
        return true;
    }

    @Override
    public boolean setComposingText(CharSequence text, int newCursorPosition) {
        replaceComposing(text.toString());
        composing = text.toString();
        return true;
    }

    @Override
    public boolean finishComposingText() {
        composing = "";
        return true;
    }

    @Override
    public boolean deleteSurroundingText(int before, int after) {
        for (int i = 0; i < before; i++) owner.key(TouchpadActivity.BACKSPACE);
        for (int i = 0; i < after; i++) owner.key(TouchpadActivity.DELETE);
        return true;
    }

    @Override
    public boolean sendKeyEvent(KeyEvent event) {
        return owner.androidKey(event, event.getAction() == KeyEvent.ACTION_DOWN);
    }

    /** Turn what Linux has (the old composing text) into the new text with as few keys as possible. */
    private void replaceComposing(String text) {
        int same = 0;
        while (same < composing.length() && same < text.length() && composing.charAt(same) == text.charAt(same)) {
            same++;
        }
        for (int i = same; i < composing.length(); i++) owner.key(TouchpadActivity.BACKSPACE);
        owner.text(text.substring(same));
    }
}
