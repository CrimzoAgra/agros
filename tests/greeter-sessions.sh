#!/usr/bin/env bash
# The login screen's session list: only the sessions that work (started by uwsm; plain Hyprland exits straight away,
# back to the login screen, so it's left out) and another desktop's own, the uwsm Hyprland one named "AgrOS" and first;
# one session left: no arrow to open a list. Its sessionList function run by node (type annotations taken off)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
qml=$here/.local/share/caelestia-greeter/shell.qml
grep -q 'trailing: root.sessions.length > 1 ? "unfold_more" : ""' "$qml" || fail "the session pill's arrow shown with one session"
grep -q 'const list = root.sessionList(text);' "$qml" || fail "the session list not made by sessionList"
command -v node >/dev/null || { echo "ok greeter-sessions (SKIPPED: no node)"; exit 0; }
fn=$(sed -n '/^    function sessionList(text: string): var {$/,/^    }$/p' "$qml" | sed 's/(text: string): var {/(text) {/')
[[ -n $fn ]] || fail "sessionList not found in shell.qml"
run() { node -e "$fn
console.log(sessionList(process.argv[1]).map(s => s.name + '=' + s.exec).join('|'))" "$1"; }
# (CachyOS's two: plain Hyprland and the uwsm one)
two=$'Hyprland\t/usr/bin/start-hyprland\tHyprland\nHyprland (uwsm-managed)\tuwsm start -e -D Hyprland hyprland.desktop\tHyprland\n'
out=$(run "$two")
[[ $out == "AgrOS=uwsm start -e -D Hyprland hyprland.desktop" ]] || fail "plain Hyprland and uwsm's: $out"
# Another desktop kept (it starts on its own), after AgrOS; one with no command left out
more=$two$'Plasma (Wayland)\t/usr/lib/plasma-dbus-run-session-if-needed startplasma-wayland\tKDE\nBroken\t \tX\n'
out=$(run "$more")
[[ $out == "AgrOS=uwsm start -e -D Hyprland hyprland.desktop|Plasma (Wayland)=/usr/lib/plasma-dbus-run-session-if-needed startplasma-wayland" ]] ||
    fail "with Plasma and a broken one: $out"
# No uwsm session at all: plain Hyprland is all there is, kept
out=$(run $'Hyprland\t/usr/bin/start-hyprland\tHyprland\n')
[[ $out == "Hyprland=/usr/bin/start-hyprland" ]] || fail "plain Hyprland alone: $out"
echo "ok greeter-sessions"
