#version 440
// caelestia-overlay: an HDR window's preview at the window's own brightness (HdrPreview.qml: the previews' layer effect).
// Compiled to hdr-preview.frag.qsb, which the shell loads: /usr/lib/qt6/bin/qsb --qt6 -o hdr-preview.frag.qsb
// hdr-preview.frag (tests/caelestia-overlay.sh checks it's this file's)
//
// Hyprland hands a capture over in SDR: each channel's light in nits, from 0.2 to 80, in sRGB's curve
// (DEFAULT_SRGB_IMAGE_DESCRIPTION; fromLinearNit). What a game shows above 80 nits is cut off there (Overwatch through
// Proton, measured: its levels even up to 254, then a third of the picture at 255), or, a window in PQ, rolled off
// into the top half (the "limited" tone mapping, user/apps.lua): Hyprland tells no one which. The shell showed that
// like the rest of the desktop, 80 nits at the desktop's white: a game's picture many times too bright. Here the light
// is shown as it is, over the desktop's own white:
// - read with sRGB's curve and its 0.2 nits back (read as gamma 2.2, a menu's 1 nit came out at a third of it);
// - the top quarter stretched up to HDR's reference white, 203 nits: what was cut off was at least 80, and left there a
//   game's white is grey beside the desktop's. shortcut: a guess at the game's white, and a PQ window's highlights stay
//   squeezed; upgrade when Hyprland says how a window's capture was mapped;
// - the desktop's saturation boost undone, and what passes its white brought down to it, colour kept;
// - written so the desktop's own gamma and tone points (user/monitors.lua's screen shader, which a game shown itself
//   doesn't get) leave it at that light: the level whose tone point, to the gamma, is the light wanted.
//   shortcut: the tone curve's inverse in straight lines between its points (under 2 levels of 255 off), and the
//   desktop's wider colours (.wideness) still go over it
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float white;       // the desktop's SDR white on that screen, nits
    float saturation;  // its SDR saturation (1: none)
    float gamma;       // the gamma the desktop is shown with there (2.2: Hyprland's own)
    float points;      // its tone points, with 0 and 1 at the ends (0: none)
    mat4 tone;         // them: a level an app draws (QML's rows 1 and 2) and the level shown in its place (rows 3 and 4)
};
layout(binding = 1) uniform sampler2D source;

const float KNEE = 60.0, CUT = 80.0, WHITE = 203.0;
const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

// The level to draw for the desktop to show this one
float untone(float shown) {
    for (int i = 0; i + 1 < int(points); i++) {
        int j = i + 1;
        float y0 = tone[i % 4][2 + i / 4], y1 = tone[j % 4][2 + j / 4];
        if (shown <= y1) {
            float x0 = tone[i % 4][i / 4], x1 = tone[j % 4][j / 4];
            return x0 + (shown - y0) * (x1 - x0) / (y1 - y0);
        }
    }
    return shown;
}

void main() {
    vec4 p = texture(source, qt_TexCoord0);
    if (p.a <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }
    vec3 c = p.rgb / p.a;
    vec3 e = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
    // (the 0.2 nits in over the first levels: a black stays black)
    vec3 n = e * (CUT - 0.2) + 0.2 * min(e * 800.0, 1.0);
    float top = max(n.r, max(n.g, n.b));
    if (top > KNEE) {
        float t = (top - KNEE) / (CUT - KNEE);
        n *= (top + (WHITE - CUT) * t * t) / top;
    }
    n = max(mix(vec3(dot(n, LUMA)), n, 1.0 / max(saturation, 0.01)), 0.0);
    top = max(n.r, max(n.g, n.b));
    if (top > white)
        n *= white / top;
    vec3 v = pow(n / white, vec3(1.0 / gamma));
    fragColor = vec4(vec3(untone(v.r), untone(v.g), untone(v.b)) * p.a, p.a) * qt_Opacity;
}
