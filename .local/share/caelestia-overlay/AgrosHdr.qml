pragma Singleton

// caelestia-overlay: an HDR window's previews (the dock's, the workspace previews', window peek's) as bright as the
// window itself. Hyprland hands a capture over in SDR, the window's light over an SDR white of 80 nits, all above 40
// rolled off into the top half; the shell showed that like the rest of the desktop, white at the screen's SDR brightness:
// a game's picture two to three times too bright, and flat. Taken back by a shader over the preview (hdr-preview.frag,
// which says how; its compiled .qsb beside this), for a window tagged hdr (user/apps.lua: started in HDR, game-hdr) on a
// screen in HDR: its light shown as it is, up to the desktop's white. shortcut: by the tag, so a game started in HDR
// but with its own HDR off comes out dark, and HDR video (mpv) isn't done; Hyprland tells no one a window's colour
// space. The desktop's own gamma and tone points (user/monitors.lua's shader) still go over it: mid-tones a little
// darker than the game's

import QtQuick
import Quickshell
import Quickshell.Hyprland

Singleton {
    // The screen's SDR white (nits) and saturation for a window (its lastIpcObject), or null: not HDR, or not shown so
    function boost(ipc: var): var {
        if (!(ipc?.tags ?? []).some(t => /^hdr\*?$/.test(t)))
            return null;
        const mon = Hyprland.monitors.values.find(m => m.id === ipc.monitor)?.lastIpcObject;
        if (mon?.colorManagementPreset !== "hdr")
            return null;
        return {
            white: (mon.sdrMaxLuminance || 80) * (mon.sdrBrightness || 1),
            saturation: mon.sdrSaturation || 1
        };
    }

    // The previews' layer effect's shader (a ShaderEffect with the two as its "white" and "saturation")
    readonly property url shader: Qt.resolvedUrl("hdr-preview.frag.qsb")
}
