#!/usr/bin/env bash
# nightlight: gammastep started with Settings' warmth (and fixed hours, a half hour's change after each) over your own
# config.ini's lines, left running untouched when nothing changed, restarted when something did, stopped when turned
# off; nothing before Hyprland's ready. Sunset and sunrise where the weather is (its "lat,lon", or its last forecast's
# place for the same setting) as a manual location over geoclue (which finds nothing offline, and gammastep waited
# untinted, said nowhere), your own manual one kept; with no place at all, --unplaced says so for Settings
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
grep -qx 'temp-night=3200' "$conf" && grep -qx 'dusk-time=21:00-21:30' "$conf" && grep -qx 'dawn-time=07:15-07:45' "$conf" ||
    fail "warmth and hours: $(cat "$conf")"
rm "$t/calls"
set_ '{"nightlight": false}'
nl
[[ $(cat "$t/calls") == stop && ! -e $conf ]] || fail "not stopped when turned off: $(cat "$t/calls" 2>&1)"

# The weather's place: geoclue's line out, the place in as a manual location (your file's other lines kept)
printf '[general]\nlocation-provider=geoclue2\nadjustment-method=wayland\nfade=1\n' >"$home/.config/gammastep/config.ini"
mkdir -p "$home/.config/caelestia" "$home/.cache/caelestia"
weather() { echo "{\"services\": {\"weatherLocation\": \"$1\"}}" >"$home/.config/caelestia/shell.json"; }
unplaced() { HOME=$home PATH=$t/bin:$PATH bash "$here/.local/bin/nightlight" --unplaced; }
set_ '{"nightlight": true}'
weather "41.1821,-8.6891"
rm -f "$t/calls"; nl
[[ $(cat "$t/calls") == "start $conf" ]] || fail "not started with the weather's place: $(cat "$t/calls" 2>&1)"
grep -qx 'location-provider=manual' "$conf" && ! grep -q geoclue2 "$conf" && grep -qx 'lat=41.1821' "$conf" &&
    grep -qx 'lon=-8.6891' "$conf" && grep -qx 'adjustment-method=wayland' "$conf" ||
    fail "the weather's place not the location: $(cat "$conf")"
[[ -z $(unplaced) ]] || fail "unknown with a place"
# ...a town: where its last forecast was for, when it was for that same setting
weather "Porto"
echo '{"setting": "Porto", "city": "Porto", "data": {"latitude": 41.15, "longitude": -8.61}}' >"$home/.cache/caelestia/agros-weather.json"
nl
grep -qx 'lat=41.15' "$conf" && grep -qx 'lon=-8.61' "$conf" || fail "the forecast's place not used: $(cat "$conf")"
# ...a forecast for another place (the setting changed since): not used, geoclue's line kept; Settings told
weather "Lisbon"
nl
grep -qx 'location-provider=geoclue2' "$conf" && ! grep -q '^lat=' "$conf" || fail "another place's forecast used: $(cat "$conf")"
[[ $(unplaced) == "Location unknown:"* ]] || fail "no place, nothing said: $(unplaced)"
# ...nothing said with fixed hours, nor with it off, nor with your own manual location
set_ '{"nightlight": true, "nightlight.from": "21:00", "nightlight.to": "07:00"}'
[[ -z $(unplaced) ]] || fail "unknown said with fixed hours"
set_ '{"nightlight": false}'
[[ -z $(unplaced) ]] || fail "unknown said while off"
set_ '{"nightlight": true}'
printf '[general]\nlocation-provider=manual\n[manual]\nlat=38.7\nlon=-9.1\n' >"$home/.config/gammastep/config.ini"
weather "41.1821,-8.6891"
[[ -z $(unplaced) ]] || fail "unknown said with your own place"
nl
grep -qx 'lat=38.7' "$conf" && ! grep -q 'lat=41' "$conf" || fail "your own place replaced: $(cat "$conf")"
echo "ok nightlight"
