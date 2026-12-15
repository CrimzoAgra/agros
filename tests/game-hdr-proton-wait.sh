#!/usr/bin/env bash
# game-hdr --install: Steam's default Proton never moves to a GE-Proton under 3 days old (update-kinds' AGROS_PROTON_WAIT:
# "it becomes Steam's default for every game, so a broken build is left time to be pulled"; manual 09: "each release
# once it's 3 days old"). umu (Lutris's ge-proton, Faugus's "Proton-GE Latest") puts the newest release in Steam's
# compatibilitytools.d the day it's out (no .agros-installed mark; its version file's time its build's): game-hdr took
# it as the default at the next Steam start all the same
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
home=$t/home steam=$t/home/.local/share/Steam
tools=$steam/compatibilitytools.d cv=$steam/config/config.vdf
mkdir -p "$steam/steamapps" "$steam/config" "$home/.local/state/agros"
now=$(date +%s)
tool() {  # tool <release> <its version file's time> [mark]: a GE-Proton folder as update-kinds (marked) or umu leaves it
    local d=$tools/$1-x86_64
    mkdir -p "$d"
    printf '"compatibilitytools"\n{\n  "compat_tools"\n  {\n    "%s-x86_64" // Internal name of this tool\n    {\n    }\n  }\n}\n' "$1" >"$d/compatibilitytool.vdf"
    echo "$2 $1" >"$d/version"
    [[ -z ${3:-} ]] || : >"$d/.agros-installed"
}
tool GE-Proton11-17 $((now - 7 * 86400)) mark  # (update-kinds': out a week)
tool GE-Proton11-18 $((now - 13 * 3600))       # (umu's: out 13 hours, fetched for a Lutris game)
printf '"InstallConfigStore"\n{\n\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n\t\t\t\t"CompatToolMapping"\n\t\t\t\t{\n\t\t\t\t\t"0"\n\t\t\t\t\t{\n\t\t\t\t\t\t"name"\t\t"GE-Proton11-17-x86_64"\n\t\t\t\t\t\t"config"\t\t""\n\t\t\t\t\t\t"priority"\t\t"75"\n\t\t\t\t\t}\n\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n}\n' >"$cv"
echo GE-Proton11-17-x86_64 >"$home/.local/state/agros/steam-default-proton"  # (game-hdr set it)
HOME=$home python3 "$here/.local/bin/game-hdr" --install >/dev/null
d=$(sed -n '/^\t\t\t\t\t"0"$/,/^\t\t\t\t\t}$/s/^\t\t\t\t\t\t"name"\t\t"\(.*\)"$/\1/p' "$cv")
[[ $d == GE-Proton11-17-x86_64 ]] || fail "Steam's default moved to a GE-Proton out 13 hours (umu's download): $d"
# A release its maker took back ("do not use" in its title: update-kinds notes it), out 3 days by now: still not the
# default (GE-Proton11-18 "bugged, do not use", the day it turned 3 days old); not noted any more, it is
tool GE-Proton11-18 $((now - 4 * 86400))
printf 'GE-Proton11-18\n\n' >"$home/.local/state/agros/proton-withdrawn-proton-ge-custom"
HOME=$home python3 "$here/.local/bin/game-hdr" --install >/dev/null
d=$(sed -n '/^\t\t\t\t\t"0"$/,/^\t\t\t\t\t}$/s/^\t\t\t\t\t\t"name"\t\t"\(.*\)"$/\1/p' "$cv")
[[ $d == GE-Proton11-17-x86_64 ]] || fail "Steam's default moved to a GE-Proton its maker took back: $d"
rm "$home/.local/state/agros/proton-withdrawn-proton-ge-custom"
HOME=$home python3 "$here/.local/bin/game-hdr" --install >/dev/null
d=$(sed -n '/^\t\t\t\t\t"0"$/,/^\t\t\t\t\t}$/s/^\t\t\t\t\t\t"name"\t\t"\(.*\)"$/\1/p' "$cv")
[[ $d == GE-Proton11-18-x86_64 ]] || fail "Steam's default not moved to a GE-Proton out 4 days, not taken back: $d"
echo "ok game-hdr-proton-wait"
