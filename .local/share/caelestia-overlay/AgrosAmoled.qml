// caelestia-overlay (amoled, Caelestia after 2.6.0): Settings' AMOLED black where the shell uses the scheme's
// backgrounds. There its colours are made in C++ (caelestia-lib), with no QML of theirs to change as 2.6.0's
pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Scheme

Singleton {
    // On unless the settings say it's off (none, or unreadable: on), in dark mode
    readonly property bool on: DotsSettings.values["look.amoled"] !== false && Colours.mode !== ColoursImpl.Light

    // A background (the bar, its border, the panels): black, its transparency kept
    function black(c: color): color {
        return on ? Qt.rgba(0, 0, 0, c.a) : c;
    }

    // A surface on one (cards, pills, the bar's entries): darkened to match, still apart from it and each other
    function dark(c: color): color {
        return on ? Qt.darker(c, 1.7) : c;
    }
}
