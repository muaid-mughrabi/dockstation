package app.dockstation;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.widget.Toast;

/**
 * "Linux files" icon: Android's built-in Files app on Termux's files, where "Linux" is the Linux
 * home folder (~/Linux, made by install-desktop.sh). Some phones give that Files app no icon of
 * its own. It opens roots only, so the Linux folder is one tap further.
 */
public final class FilesActivity extends Activity {
    private static final Uri TERMUX_ROOT = Uri.parse(
            "content://com.termux.documents/root/%2Fdata%2Fdata%2Fcom.termux%2Ffiles%2Fhome");

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        Intent i = new Intent(Intent.ACTION_VIEW);
        i.setDataAndType(TERMUX_ROOT, "vnd.android.document/root");
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            startActivity(i);
        } catch (ActivityNotFoundException e) {
            Toast.makeText(this, "No Files app found", Toast.LENGTH_LONG).show();
        }
        finish();
    }
}
