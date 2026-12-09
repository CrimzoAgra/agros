#!/usr/bin/env bash
# nightlight: gammastep started with Settings' warmth (and fixed hours, a half hour's change after each) over your own
# config.ini's lines, left running untouched when nothing changed, restarted when something did, stopped when turned
# off; nothing before Hyprland's ready
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
home=$t/home run=$t/run
mkdir -p "$home/.config/dots" "$home/.config/gammastep" "$run"
printf '[general]\nlocation-provider=manual\nadjustment-method=wayland\ntemp-day=6500\ntemp-night=4000\nfade=1\n[manual]\nlat=38.7\nlon=-9.1\n' \
    >"$home/.config/gammastep/config.ini"
stub hyprctl "[[ ! -e $t/not-ready ]]"
stub pgrep "[[ -e $t/running ]]"
stub pkill "rm -f $t/running; echo stop >>$t/calls"
stub gammastep "touch $t/running; echo \"start \$2\" >>$t/calls"
stub setsid "shift; \"\$@\""
nl() { HOME=$home XDG_RUNTIME_DIR=$run PATH=$t/bin:$PATH bash "$here/.local/bin/nightlight"; }
set_() { echo "$1" >"$home/.config/dots/settings.json"; }
conf=$run/agros-nightlight.ini
set_ '{}'
nl; [[ ! -e $t/calls ]] || fail "started while off: $(cat "$t/calls")"
set_ '{"nightlight": true}'
touch "$t/not-ready"; nl; rm "$t/not-ready"
[[ ! -e $t/calls ]] || fail "started before Hyprland was ready"
nl
[[ $(cat "$t/calls") == "start $conf" ]] || fail "not started when on: $(cat "$t/calls" 2>&1)"
grep -qx 'temp-night=4000' "$conf" && grep -qx 'lat=38.7' "$conf" && ! grep -q 'dawn-time' "$conf" ||
    fail "the default copy: $(cat "$conf")"
[[ $(grep -c '^temp-night=' "$conf") == 1 ]] || fail "your temp-night line kept beside Settings': $(cat "$conf")"
rm "$t/calls"; nl
[[ ! -e $t/calls ]] || fail "restarted with nothing changed: $(cat "$t/calls")"
set_ '{"nightlight": true, "nightlight.warmth": 3200, "nightlight.from": "21:00", "nightlight.to": "7:15"}'
nl
[[ $(cat "$t/calls") == $'stop\nstart '"$conf" ]] || fail "not restarted on a change: $(cat "$t/calls")"
grep -qx 'temp-night=3200' "$conf" && grep -qx 'dusk-time=21:00-21:30' "$conf" && grep -qx 'dawn-time=7:15-07:45' "$conf" ||
    fail "warmth and hours: $(cat "$conf")"
rm "$t/calls"
set_ '{"nightlight": false}'
nl
[[ $(cat "$t/calls") == stop && ! -e $conf ]] || fail "not stopped when turned off: $(cat "$t/calls" 2>&1)"
echo "ok nightlight"
