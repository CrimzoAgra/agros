pragma Singleton

// caelestia-overlay: whether the session is locked (Lock.qml sets it; split_windows in patch.py), for what in the shell
// must stand aside for the lock screen: Drawers.qml's focus grab, which kept the keyboard from it. And (lock_sleep)
// whether the PC is going to sleep (IdleMonitors.qml: the lock screen hidden till it wakes), and how many of the lock's
// screens have the keyboard (LockSurface.qml: none while locked, Lock.qml hands it over again), and each wake

import Quickshell

Singleton {
    property bool locked
    property bool sleeping
    property int keyboard
    property int woke  // (one more at each wake)
}
