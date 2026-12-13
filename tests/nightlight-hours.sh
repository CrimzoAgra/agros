#!/usr/bin/env bash
# nightlight: fixed hours that cross midnight (From 23:45, or a night starting after midnight like 00:30) still give
# gammastep a config it takes: gammastep wants dawn-start <= dawn-end <= dusk-start <= dusk-end within one day, and
# exits with "Invalid dawn/dusk time configuration!" otherwise, so the night light silently never turns on
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
home=$t/home run=$t/run
mkdir -p "$home/.config/dots" "$home/.config/gammastep" "$run"
printf '[general]\nlocation-provider=manual\n[manual]\nlat=38.7\nlon=-9.1\n' >"$home/.config/gammastep/config.ini"
stub hyprctl 'exit 0'
stub pgrep 'exit 1'
stub pkill 'exit 0'
stub gammastep 'exit 0'
stub setsid 'shift; "$@"'
conf=$run/agros-nightlight.ini
mins() { local h=${1%%:*} m=${1#*:}; echo $((10#$h * 60 + 10#$m)); }
# gammastep's own check (main.c: the time ranges in one day, dawn before dusk)
valid() {
    local dawn dusk
    dawn=$(sed -n 's/^dawn-time=//p' "$conf") dusk=$(sed -n 's/^dusk-time=//p' "$conf")
    local a b c d
    a=$(mins "${dawn%-*}") b=$(mins "${dawn#*-}") c=$(mins "${dusk%-*}") d=$(mins "${dusk#*-}")
    ((a <= b && b <= c && c <= d))
}
bad=()
for pair in 21:00/07:00 23:45/07:00 23:30/06:00 00:30/07:00 22:00/23:50; do
    echo "{\"nightlight\": true, \"nightlight.from\": \"${pair%/*}\", \"nightlight.to\": \"${pair#*/}\"}" >"$home/.config/dots/settings.json"
    HOME=$home XDG_RUNTIME_DIR=$run PATH=$t/bin:$PATH bash "$here/.local/bin/nightlight"
    valid || bad+=("From ${pair%/*} To ${pair#*/}: $(grep -E '^(dawn|dusk)-time' "$conf" | tr '\n' ' ')")
done
((${#bad[@]} == 0)) || fail "gammastep refuses these hours (night light never on): $(printf '%s; ' "${bad[@]}")"
echo "ok nightlight-hours"
