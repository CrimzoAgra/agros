pragma Singleton

// caelestia-overlay: the dock's pins (~/.config/quickshell/sidedock/pins.json, which caelestia-pin writes), read once
// for the whole shell, each with the launcher entry it names: every Super menu row read and watched the file itself
// (again for each row made while scrolling or typing) and looked every pin up, and each screen's dock read it too

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var list: []
    // (each pin's entry id: one stored under an older name, "Spotify" for com.spotify.Client, matches its app)
    readonly property var ids: list.map(p => (DesktopEntries.byId(p) ?? DesktopEntries.heuristicLookup(p))?.id ?? p)

    // The pin as stored for an app's entry id ("" if not pinned)
    function pinFor(appId: string): string {
        const i = ids.findIndex((id, k) => id === appId || list[k] === appId);
        return appId !== "" && i >= 0 ? list[i] : "";
    }

    FileView {
        path: `${Quickshell.env("HOME")}/.config/quickshell/sidedock/pins.json`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const pins = JSON.parse(text());
                root.list = Array.isArray(pins) ? pins : []; // (a hand edit that isn't a list: no pins, not a dock that errors)
            } catch (e) {}
        }
    }
}
