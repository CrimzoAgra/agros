pragma Singleton

// caelestia-overlay: the Settings app's settings (~/.config/dots/settings.json), read and parsed once for the whole
// shell, again as it changes. Each screen's wallpaper, the workspace previews (on every one opened), the lock screen
// (twice a screen) and AMOLED black each read and parsed it on their own. Read at once, before anything shows: the
// first frame in its colours and wallpapers

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var values: ({})

    function parse(text: string): void {
        try {
            const all = JSON.parse(text);
            values = all && typeof all === "object" ? all : {};
        } catch (e) {
            values = {}; // (unreadable: every setting at its default)
        }
    }

    Component.onCompleted: parse(file.text())

    FileView {
        id: file

        path: `${Quickshell.env("HOME")}/.config/dots/settings.json`
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.parse(text())
        onLoadFailed: root.values = {}
    }
}
