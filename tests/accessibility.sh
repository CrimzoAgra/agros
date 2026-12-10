#!/usr/bin/env bash
# accessibility (Settings' Mouse and keyboard > Accessibility): at its defaults nothing is touched (GTK, Qt, Caelestia,
# the pointer as before); the pointer's size set in Hyprland at once and in GTK, once per change; the app text size in
# GTK and Qt's fonts (qtengine), back to their own sizes at 100%; Reduce motion puts Caelestia's animations near none
# and takes that out again; nothing before Hyprland's ready. X11 apps' pointer size (uwsm's env.d) from the setting
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v jq >/dev/null || { skipped "no jq"; echo "ok accessibility"; exit 0; }
home=$t/home
mkdir -p "$home/.config/dots" "$home/.config/caelestia" "$home/.config/qtengine"
echo '{"appearance": {"font": {"size": {"scale": 1}}}}' >"$home/.config/caelestia/shell.json"
echo '{"theme": {"font": {"family": "Sans Serif", "size": 12}, "fontFixed": {"family": "Monospace", "size": 11}}}' \
    >"$home/.config/qtengine/config.json"
stub hyprctl "[[ -e $t/not-ready ]] && exit 1; [[ \$1 == setcursor ]] && echo \"hyprctl \$*\" >>$t/calls; exit 0"
stub gsettings "echo \"gsettings \$*\" >>$t/calls"
run() { HOME=$home XCURSOR_THEME=Bibata-Modern-Ice PATH=$t/bin:$PATH "$here/.local/bin/accessibility"; }
set_() { echo "$1" >"$home/.config/dots/settings.json"; }
calls() { cat "$t/calls" 2>/dev/null; rm -f "$t/calls"; }
qt() { jq -c '[.theme.font.size, .theme.fontFixed.size]' "$home/.config/qtengine/config.json"; }
shell0=$(cat "$home/.config/caelestia/shell.json") qt0=$(cat "$home/.config/qtengine/config.json")

# Defaults: nothing called, nothing written
set_ '{}'
run
[[ -z $(calls) && $(cat "$home/.config/caelestia/shell.json") == "$shell0" && $(cat "$home/.config/qtengine/config.json") == "$qt0" ]] ||
    fail "something touched at the defaults"
# Hyprland not ready: nothing
touch "$t/not-ready"; set_ '{"caelestia-vars.cursorSize": 48}'; run; rm "$t/not-ready"
[[ -z $(calls) ]] || fail "applied before Hyprland was ready"
# The pointer: in Hyprland and GTK, once
run
[[ $(calls) == $'hyprctl setcursor Bibata-Modern-Ice 48\ngsettings set org.gnome.desktop.interface cursor-size 48' ]] ||
    fail "the pointer's size not applied"
run
[[ -z $(calls) ]] || fail "applied again with nothing changed"
# App text size: GTK's factor, Qt's fonts from their own sizes; back at 100% to them exactly
set_ '{"caelestia-vars.cursorSize": 48, "access.text_scale": "1.25"}'
run
[[ $(calls) == "gsettings set org.gnome.desktop.interface text-scaling-factor 1.25" ]] || fail "GTK's text size"
[[ $(qt) == "[15,14]" ]] || fail "Qt's text size at 125%: $(qt)"
set_ '{"caelestia-vars.cursorSize": 48, "access.text_scale": "1.5"}'
run; calls >/dev/null
[[ $(qt) == "[18,17]" ]] || fail "Qt's text size from 125% to 150%: $(qt)"
set_ '{"caelestia-vars.cursorSize": 48}'
run
[[ $(calls) == "gsettings set org.gnome.desktop.interface text-scaling-factor 1" && $(qt) == "[12,11]" ]] ||
    fail "back to 100%: $(qt)"
jq -e '.theme.font.family == "Sans Serif"' "$home/.config/qtengine/config.json" >/dev/null || fail "Qt's fonts lost"
# Reduce motion: Caelestia's animations near none, its other settings kept; off: the option taken out again
set_ '{"caelestia-vars.cursorSize": 48, "access.reduce_motion": true}'
run
[[ $(jq -c .appearance "$home/.config/caelestia/shell.json") == '{"font":{"size":{"scale":1}},"anim":{"durations":{"scale":0.01}}}' ]] ||
    fail "Reduce motion: $(cat "$home/.config/caelestia/shell.json")"
set_ '{"caelestia-vars.cursorSize": 48}'
run
[[ $(jq -c .appearance "$home/.config/caelestia/shell.json") == '{"font":{"size":{"scale":1}},"anim":{"durations":{}}}' ]] ||
    fail "Reduce motion off: $(cat "$home/.config/caelestia/shell.json")"
# X11 apps' pointer (uwsm's env.d/cursor.sh, sourced by sh): the setting's size, 24 without one or with nonsense
size() { HOME=$home PATH=$t/bin:$PATH sh -c '. "$1"; echo "$XCURSOR_THEME $XCURSOR_SIZE"' sh "$here/.config/uwsm/env.d/cursor.sh"; }
[[ $(size) == "Bibata-Modern-Ice 48" ]] || fail "X11 apps' pointer size: $(size)"
set_ '{"caelestia-vars.cursorSize": "x; rm -rf /"}'
[[ $(size) == "Bibata-Modern-Ice 24" ]] || fail "a broken size taken: $(size)"
rm "$home/.config/dots/settings.json"
[[ $(size) == "Bibata-Modern-Ice 24" ]] || fail "no settings: $(size)"
echo "ok accessibility"
