pragma Singleton

// caelestia-overlay: an HDR window's previews (the dock's, the workspace previews', window peek's) as bright as the
// window itself. Hyprland hands a capture over in SDR, the window's light over an SDR white of 80 nits; the shell
// showed that like the rest of the desktop, white at the screen's SDR brightness: a game's picture many times too
// bright. Shown as it is by a shader over the preview (HdrPreview.qml, hdr-preview.frag, which says how), for a window
// tagged hdr (user/apps.lua: started in HDR, game-hdr) on a screen in HDR. shortcut: by the tag, so a game started in
// HDR but with its own HDR off comes out dark, and HDR video (mpv) isn't done; Hyprland tells no one a window's colour
// space

import QtQuick
import Quickshell
import Quickshell.Hyprland

Singleton {
    function tagged(ipc: var): bool {
        return (ipc?.tags ?? []).some(t => /^hdr\*?$/.test(t));
    }

    // A screen's tone points ("110:110,177:165": user/monitors.lua's tone_points, the same ones turned down) as the
    // shader takes them, { points, tone }: 0 and 1 at the ends, the levels drawn in the matrix's first two rows and the
    // levels shown in the last two
    function curve(text: var): var {
        if (typeof text !== "string" || !/^\d+:\d+(,\d+:\d+){0,5}$/.test(text))
            return null;
        const x = [0], y = [0];
        for (const pair of text.split(",")) {
            const [a, b] = pair.split(":").map(v => v / 255);
            if (a <= x[x.length - 1] || b <= y[y.length - 1] || a >= 1 || b >= 1)
                return null;
            x.push(a);
            y.push(b);
        }
        const points = x.length + 1;
        while (x.length < 8) {
            x.push(1);
            y.push(1);
        }
        return {
            points,
            tone: Qt.matrix4x4(...x, ...y)
        };
    }

    // What the shader needs for a window (its lastIpcObject), or null (not HDR, or not on a screen in HDR): the screen's
    // SDR white (nits) and saturation, and the gamma and tone points the desktop is shown with there (user/monitors.lua's
    // screen shader, on under the same terms as there: HDR always, one of the three set, and no window started in HDR
    // showing on that screen)
    function boost(ipc: var): var {
        if (!tagged(ipc))
            return null;
        const screen = Hyprland.monitors.values.find(m => m.id === ipc.monitor);
        const mon = screen?.lastIpcObject;
        if (mon?.colorManagementPreset !== "hdr")
            return null;
        const out = {
            white: (mon.sdrMaxLuminance || 80) * (mon.sdrBrightness || 1),
            saturation: mon.sdrSaturation || 1,
            gamma: 2.2,
            points: 0
        };
        const set = key => DotsSettings.values[`screens.${mon.description || mon.name}.${key}`];
        const gamma = Number(set("gamma")), wide = Number(set("wideness"));
        const steeper = gamma > 2.2 && gamma <= 3;
        const tone = curve(set("tone"));
        const shown = Hyprland.toplevels.values.some(t => {
            // (by name: a special workspace has no id there, and a screen showing none names it "")
            const at = t.lastIpcObject?.workspace?.name;
            const active = screen.activeWorkspace?.name ?? mon.activeWorkspace?.name;
            return !!at && (at === active || at === mon.specialWorkspace?.name) && tagged(t.lastIpcObject);
        });
        if (set("hdr") !== "on" || shown || !(steeper || wide > 0 && wide <= 100 || tone))
            return out;
        return Object.assign(out, steeper ? {
            gamma
        } : {}, tone);
    }
}
