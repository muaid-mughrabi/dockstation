package app.dockstation;

import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

/**
 * Quick-settings tile "Monitor input". On (default): while the phone has focus, the external
 * keyboard still types into the Linux desktop on the monitor ({@link InputRouterService}).
 * Off: Android's normal behaviour (the keyboard follows the screen you touched last).
 */
public final class DesktopTileService extends TileService {
    @Override
    public void onStartListening() {
        update();
    }

    @Override
    public void onClick() {
        Prefs.setMonitorInput(this, !Prefs.monitorInput(this));
        update();
        InputRouterService.refresh();
    }

    private void update() {
        Tile t = getQsTile();
        if (t == null) return;
        boolean on = Prefs.monitorInput(this);
        t.setLabel("Monitor input");
        t.setSubtitle(on ? "Keyboard → Linux" : "Off");
        t.setState(on ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
        t.updateTile();
    }
}
