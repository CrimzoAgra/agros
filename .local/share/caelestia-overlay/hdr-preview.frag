#version 440
// caelestia-overlay: an HDR window's preview at the window's own brightness (AgrosHdr.qml: the previews' layer effect).
// Compiled to hdr-preview.frag.qsb, which the shell loads: /usr/lib/qt6/bin/qsb --qt6 -o hdr-preview.frag.qsb
// hdr-preview.frag (tests/caelestia-overlay.sh checks it's this file's)
//
// Hyprland hands a capture over in SDR: the window's light in nits over an SDR white of 80, as it is up to a knee at 40
// nits, and all above rolled off into the 40 nits left (its "limited" tone mapping, user/apps.lua's rule: tonemap.glsl's
// knee + (l - knee) / (1 + a (l - knee)), a = (max - 80) / ((max - knee) (80 - knee)), max = 10,000 nits * 80 / 203).
// A game's picture, mostly above 40 nits, came out all in the top half: shown at the desktop's white, 2-3 times too
// bright and flat. Here the roll-off is taken back, and the light shown as it is over the desktop's own white (what
// passes it brought down to it, its colour kept), its saturation boost undone
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float white;       // the desktop's SDR white on that screen, nits
    float saturation;  // its SDR saturation (1: none)
};
layout(binding = 1) uniform sampler2D source;

const float KNEE = 40.0, A = 0.024744;
const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

void main() {
    vec4 p = texture(source, qt_TexCoord0);
    if (p.a <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }
    vec3 n = pow(p.rgb / p.a, vec3(2.2)) * 80.0;
    float y = dot(n, LUMA);
    if (y > KNEE) {
        float d = y - KNEE;
        n *= (KNEE + d / max(1.0 - A * d, 0.02)) / y;
    }
    n = max(mix(vec3(dot(n, LUMA)), n, 1.0 / max(saturation, 0.01)), 0.0);
    float top = max(n.r, max(n.g, n.b));
    if (top > white)
        n *= white / top;
    fragColor = vec4(pow(n / white, vec3(1.0 / 2.2)) * p.a, p.a) * qt_Opacity;
}
