pragma Singleton

// caelestia-overlay: an HDR window's previews (the dock's, the workspace previews', window peek's) as bright as the
// window itself. Hyprland hands a capture over in SDR, the window's HDR picture tone-mapped into it with its reference
// white (203 nits) as SDR white; the shell then shows that like the rest of the desktop, white at the screen's SDR
// brightness (250 nits) and colours at its SDR saturation (120%): about 25% too bright, too saturated. Undone for a
// window tagged hdr (user/apps.lua: started in HDR, game-hdr) on a screen in HDR: a black veil over it (dim) and less
// saturation (desaturate), both 0 otherwise. shortcut: by the tag, so a game started in HDR but with its own HDR off is
// dimmed too, and HDR video (mpv) isn't; Hyprland tells no one a window's colour space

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

    // The veil's opacity: the picture scaled by 203 / white in light, as the capture's encoding (gamma 2.2) holds it
    function dim(ipc: var): real {
        const b = boost(ipc);
        return b && b.white > 203 ? 1 - Math.pow(203 / b.white, 1 / 2.2) : 0;
    }

    // MultiEffect's saturation (-1 grey to 0 as it is): the screen's boost taken back
    function desaturate(ipc: var): real {
        const b = boost(ipc);
        return b && b.saturation > 1 ? -(1 - 1 / b.saturation) : 0;
    }
}
