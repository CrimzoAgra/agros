#!/usr/bin/env bash
# hdr-pattern: the screen shader for a game's HDR calibration pattern: on that screen only, a box in its middle (sized
# by the screen's scale), the logo at the level asked as a PQ signal value (ST 2084: 100 nits 0.5081, 1000 nits 0.7518),
# its ground the signal's maximum (white) or none (black); set through hyprctl, under another name each time, taken off
# by hide; refused on a screen that isn't in HDR. The shader itself checked by glslangValidator where it's installed
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin" "$XDG_RUNTIME_DIR"
cat >"$t/bin/hyprctl" <<EOF
#!/bin/sh
if [ "\$1 \$2" = "-j layers" ]; then
    echo "\${LAYERS:-{\}}"
elif [ "\$1" = -j ]; then
    echo '[{"id":0,"name":"HDMI-A-1","scale":1,"colorManagementPreset":"srgb","sdrMaxLuminance":80,"sdrBrightness":1},
           {"id":1,"name":"DP-1","scale":1.25,"colorManagementPreset":"hdr","sdrMaxLuminance":200,"sdrBrightness":1}]'
else
    echo "\$*" >>"$t/calls"; echo "\${REFUSE:-ok}"
fi
EOF
chmod +x "$t/bin/hyprctl"
run() { PATH=$t/bin:$PATH python3 "$here/.local/bin/hdr-pattern" "$@"; }
a=$XDG_RUNTIME_DIR/agros-hdr-pattern-a.frag b=$XDG_RUNTIME_DIR/agros-hdr-pattern-b.frag

run show DP-1 white 1000 400 200
[[ -f $a ]] || fail "no shader written"
grep -q 'wl_output == 1 && d.x < 250.0 && d.y < 125.0' "$a" || fail "not that screen's, or the box not by its scale: $(grep wl_output "$a")"
grep -q 'mix(1.000000, 0.7518[0-9]*, logo)' "$a" || fail "white: not the signal's maximum with the logo at 1000 nits: $(grep mix "$a")"
grep -qF "hl.config({ decoration = { screen_shader = \"$a\" } })" "$t/calls" || fail "not set in Hyprland: $(cat "$t/calls")"
if command -v glslangValidator >/dev/null; then
    glslangValidator -S frag "$a" >"$t/glsl" 2>&1 || fail "the shader doesn't compile: $(cat "$t/glsl")"
fi
# The next level: another file (Hyprland reads a shader again when its setting changes), the one before removed
run show DP-1 black 100 400 200
[[ -f $b && ! -e $a ]] || fail "the next shader not under another name, or the last one left: $(ls "$XDG_RUNTIME_DIR")"
grep -q 'mix(0.000000, 0.5080[0-9]*, logo)' "$b" || fail "black: not on no signal with the logo at 100 nits: $(grep mix "$b")"
grep -qF "screen_shader = \"$b\"" "$t/calls" || fail "the next shader not set"
# One Hyprland refuses: its file not left, so the next goes under the other name than the one set ($b)
REFUSE=error run show DP-1 black 200 400 200 2>/dev/null && fail "a refused shader not said so"
run show DP-1 black 300 400 200
[[ -f $a && ! -e $b ]] && grep -qF "screen_shader = \"$a\"" <<<"$(tail -1 "$t/calls")" ||
    fail "after a refused shader, the next under the name already set: $(ls "$XDG_RUNTIME_DIR"; tail -1 "$t/calls")"
# A screen that isn't in HDR, or isn't there: refused, nothing set
: >"$t/calls"
run show HDMI-A-1 white 1000 400 200 2>/dev/null && fail "a pattern on a screen that isn't in HDR"
run show DP-9 white 1000 400 200 2>/dev/null && fail "a pattern on a screen that isn't there"
[[ ! -s $t/calls ]] || fail "a shader set for a screen it's refused on: $(cat "$t/calls")"
# A hide while the calibration's window is there (a calibration opened since: the last one's late hide): nothing taken
# off, after a second for a closing window to go
run show DP-1 black 0.01 400 200
: >"$t/calls"
LAYERS='{"DP-1": {"levels": {"3": [{"namespace": "caelestia-hdr-calibrate"}]}}}' run hide
[[ ! -s $t/calls ]] && compgen -G "$XDG_RUNTIME_DIR/agros-hdr-pattern-*.frag" >/dev/null ||
    fail "a late hide took an open calibration's pattern off: $(cat "$t/calls")"
# hide: none set, the files gone
run hide
grep -qF 'screen_shader = ""' "$t/calls" || fail "hide didn't take the shader off: $(cat "$t/calls")"
compgen -G "$XDG_RUNTIME_DIR/agros-hdr-pattern-*" >/dev/null && fail "hide left a shader file"
# (and the desktop's own shader asked back: a gamma steeper than 2.2, monitors.lua's)
[[ $(tail -1 "$t/calls") == *"dots.hdr_gamma(true)"* ]] || fail "hide didn't give the desktop its own shader back: $(tail -1 "$t/calls")"
echo "ok hdr-pattern"
