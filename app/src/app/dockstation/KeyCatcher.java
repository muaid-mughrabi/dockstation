package app.dockstation;

import android.text.InputType;
import android.view.KeyEvent;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputMethodManager;

/**
 * Receives Android's on-screen keyboard and passes what is typed to Linux (TouchpadActivity):
 * text as text, Enter/Backspace/arrows as keys. Has no text of its own.
 */
final class KeyCatcher extends View {
    private final TouchpadActivity owner;

    KeyCatcher(TouchpadActivity owner) {
        super(owner);
        this.owner = owner;
        setFocusable(true);
        setFocusableInTouchMode(true);
    }

    @Override
    public boolean onCheckIsTextEditor() {
        return true;
    }

    @Override
    public InputConnection onCreateInputConnection(EditorInfo info) {
        // No suggestions: the keyboard then sends every character at once instead of whole words.
        info.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
                | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
        info.imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_FLAG_NO_FULLSCREEN
                | EditorInfo.IME_ACTION_NONE;
        return new KeyConnection(this, owner);
    }

    void toggleKeyboard() {
        InputMethodManager imm = (InputMethodManager) getContext().getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
        requestFocus();
        if (owner.keyboardShown) {
            imm.hideSoftInputFromWindow(getWindowToken(), 0);
        } else {
            imm.showSoftInput(this, InputMethodManager.SHOW_IMPLICIT);
        }
        owner.keyboardShown = !owner.keyboardShown;
    }

    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        return owner.androidKey(event, true) || super.onKeyDown(keyCode, event);
    }

    @Override
    public boolean onKeyUp(int keyCode, KeyEvent event) {
        return owner.androidKey(event, false) || super.onKeyUp(keyCode, event);
    }
}
