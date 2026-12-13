#!/usr/bin/env bash
# update-gate --runtimes-later (Settings' Updates and its list): a new Python series or a new Qt left for the shutdown,
# and with it what the same update rebuilt for it. Arch's packages name both without a version (python-soupsieve:
# "python"; kcoreaddons: "qt6-base"), so pacman's dry run lets them through: python-* installed into python3.15's
# folder under a python 3.14 that can't import them, a KF6 library needing qt_version_tag@Qt_6.13 under Qt 6.12 that
# the loader refuses, both broken until the shutdown's install
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin"
export AGROS_GATE=$t/agros-gate.conf AGROS_GATE_CACHE=$t/cache/approved
echo 'IgnorePkg = hyprland' >"$AGROS_GATE"
printf '%s\n' '[options]' 'Architecture = auto' "Include = $AGROS_GATE" >"$t/pacman.conf"
# (pacman: hyprland installed, no update of its own; what the update brings, $QU; every package's dependencies, -Si;
# the dry run passes, as pacman's does on unversioned dependencies)
# shellcheck disable=SC2016  # (expanded by the stand-in)
cat >"$t/bin/pacman" <<'P'
#!/bin/bash
args=" $* "
names=(); [[ $args == *" -- "* ]] && read -ra names <<<"${args##* -- }"
deps() { case $1 in python-*) echo "python" ;; kcoreaddons) echo "qt6-base" ;; *) echo "glibc" ;; esac; }
case $1 in
    -Q) [[ $args == *" hyprland "* ]] && echo "hyprland 0.58.0-1"; true ;;
    -Si|-Sii) for n in "${names[@]}"; do
            v=$(awk -v n="$n" '$1 == n { print $4 }' <<<"$QU"); [[ $n == hyprland ]] && v=0.58.0-1
            [[ -n $v ]] && printf 'Name            : %s\nVersion         : %s\nDepends On      : %s\n\n' "$n" "$v" "$(deps "$n")"
        done; true ;;
    -Qu) printf '%s\n' "$QU" ;;
    *) true ;;
esac
P
printf '#!/bin/sh\nexit 0\n' >"$t/bin/no-hold"
printf '#!/bin/sh\nexit 0\n' >"$t/bin/quickshell"  # (built for the Qt here: no mismatch)
printf '#!/bin/sh\nexit 1\n' >"$t/bin/agros-ring"  # (not paused)
chmod +x "$t/bin/"*
gate() { PATH=$t/bin:$PATH SONAME_HOLD=$t/bin/no-hold AGROS_RING=$t/bin/agros-ring \
    "$here/.local/bin/update-gate" "$t/pacman.conf" "$t/out.conf" --runtimes-later >/dev/null; }
held() { grep -qx -- "$1" <<<"$(pacman-conf --config "$t/out.conf" IgnorePkg)"; }

export QU=$'python 3.14.10-4 -> 3.15.0-1\npython-soupsieve 4.1.5-1 -> 4.1.5-2\nsqlite 3.54.1-3 -> 3.55.0-1'
gate
held python || fail "the new Python series not left for the shutdown"
held sqlite && fail "an update built on neither held: sqlite"
held python-soupsieve || fail "python held, its module rebuilt for 3.15 let through: installed where 3.14 can't import it"

export QU=$'qt6-base 6.12.1-2 -> 6.13.0-1\nkcoreaddons 6.21.0-1 -> 6.22.0-1'
gate
held qt6-base || fail "the new Qt not left for the shutdown"
held kcoreaddons || fail "Qt held, a library built on the new one let through: it needs qt_version_tag@Qt_6.13"
echo "ok update-gate-runtime-dependents"
