#!/usr/bin/env bash
# nightlight: fixed hours that don't cross midnight (From before To, like 02:00 to 13:00) can't be said to gammastep as
# they are (its night always spans midnight), so it widens the night one way: from 23:59 (night until To), or until
# 00:00 (night from From). The narrower of the two must win: From 02:00 To 13:00 is 2 h extra as 23:59-13:00, but
# 11 h extra (13:00 to midnight warm) as 02:00-24:00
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
bad=()
for pair in 02:00/13:00 01:00/16:00 10:00/11:00 13:00/20:00; do
    from=$(mins "${pair%/*}") to=$(mins "${pair#*/}")
    echo "{\"nightlight\": true, \"nightlight.from\": \"${pair%/*}\", \"nightlight.to\": \"${pair#*/}\"}" >"$home/.config/dots/settings.json"
    HOME=$home XDG_RUNTIME_DIR=$run PATH=$t/bin:$PATH bash "$here/.local/bin/nightlight"
    dawn=$(sed -n 's/^dawn-time=//p' "$conf") dusk=$(sed -n 's/^dusk-time=//p' "$conf")
    # Night as configured: [dusk's start, 24:00) and [00:00, dawn's start); its extra: that minus the asked From-To
    day_from=$(mins "${dawn%-*}") night_from=$(mins "${dusk%-*}")
    extra=$(( (1440 - night_from) + day_from - (to - from) ))
    best=$(( from < 1440 - to ? from : 1440 - to ))
    # (half an hour's fade and the 23:59 cut allowed)
    ((extra <= best + 31)) || bad+=("From ${pair%/*} To ${pair#*/}: dawn $dawn dusk $dusk, $extra min of extra night (could be $best)")
done
((${#bad[@]} == 0)) || fail "fixed hours widened the wrong way: $(printf '%s; ' "${bad[@]}")"
echo "ok nightlight-day-hours"
