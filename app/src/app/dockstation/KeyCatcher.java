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
        // Focusable only while the keyboard is wanted: an active text field on the phone makes some
        // phones (RedMagic) cover the monitor with "Privacy protected".
        setFocusable(false);
    }

    @Override
    public boolean onCheckIsTextEditor() {
        return true;
    }

    @Override
    public InputConnection onCreateInputConnection(EditorInfo info) {
        // No suggestions: the keyboard then sends every character at once instead of whole words.
        // Not a password type: RedMagic covers the monitor with "Privacy protected" while a password
        // field is active on the phone. No learning either: whatever is typed stays out of the
        // keyboard's dictionary.
        info.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
        info.imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_FLAG_NO_FULLSCREEN
                | EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING | EditorInfo.IME_ACTION_NONE;
        return new KeyConnection(this, owner);
    }

    void toggleKeyboard() {
        InputMethodManager imm = (InputMethodManager) getContext().getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
        android.view.WindowInsets insets = getRootWindowInsets();
        boolean shown = insets != null && insets.isVisible(android.view.WindowInsets.Type.ime());
        if (shown) {
            imm.hideSoftInputFromWindow(getWindowToken(), 0);
            clearFocus();
            setFocusable(false);
        } else {
            setFocusable(true);
            setFocusableInTouchMode(true);
            requestFocus();
            imm.showSoftInput(this, InputMethodManager.SHOW_IMPLICIT);
        }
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
