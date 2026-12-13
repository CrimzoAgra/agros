#!/usr/bin/env bash
# soname-hold (update-gate's, run twice by every update check: Settings' Updates, the 6-hourly check, the boot's
# download) reads the file lists of [agros]'s installed packages in one pacman query, not one per package: each pacman
# run loads the local database (~48 ms here), and the 25 [agros] packages installed cost 1.2 s of every check against
# 49 ms for one query of all of them (measured 2026-12-13 on an AgrOS install)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/usr/lib"
export SONAME_HOLD_LIBDIR=$t/usr/lib T=$t
mine=(pkg1 pkg2 pkg3 pkg4 pkg5 pkg6)
for p in "${mine[@]}"; do : >"$t/usr/lib/lib$p.so.1"; done
export MINE="${mine[*]}"
# pacman: [agros]'s six installed packages, one unrelated update pending, each package's own library; every run logged
# shellcheck disable=SC2016  # (expanded by the stand-in)
stub pacman 'echo "$*" >>"$T/pacman.log"
case " $* " in
    *" -Sl "*) for p in $MINE; do echo "agros $p 1-1 [installed]"; done ;;
    *" -Qu "*) echo "other 1-1 -> 2-1" ;;
    *" -Ql"*) for p in $MINE; do [[ " $* " == *" $p "* ]] && { [[ " $* " == *" -Qlq "* ]] && echo "$T/usr/lib/lib$p.so.1" || echo "$p $T/usr/lib/lib$p.so.1"; }; done ;;
esac
exit 0'
stub readelf 'exit 0'
PATH=$t/bin:$PATH "$here/.local/bin/soname-hold" "$t/pacman.conf" >/dev/null
n=$(grep -cE '(^| )-Qlq?( |$)' "$t/pacman.log" || true)
((n <= 2)) || fail "soname-hold ran pacman's file list $n times for ${#mine[@]} [agros] packages (one query per package: ~48 ms each, 1.2 s of every update check with AgrOS's 25), not once for all"
echo "ok soname-hold-one-query"
