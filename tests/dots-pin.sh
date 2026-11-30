#!/usr/bin/env bash
# Caelestia's dots at the commit agros-hyprland-settings pins: everything its package() takes from them is there (each
# of its components), and its change to their execs.lua still fits (the shell started by caelestia-start, the night
# light not started). package() stops on either, and CI's agros job then put nothing out: a pin moved on (by CI itself,
# ci/dots-next.sh, once every test passes with it) is checked here before it's taken
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
if ! caelestia_dots; then
    skipped "Caelestia's dots at the pinned commit couldn't be fetched"
    echo "skip dots-pin (Caelestia's dots couldn't be fetched)"
    exit 0
fi
# (the PKGBUILD's own lists and sed, as package() has them)
# shellcheck disable=SC1091,SC2154  # (the PKGBUILD's variables)
read -r -a comps < <(startdir=$here/packages/agros-hyprland-settings; . "$startdir/PKGBUILD"; echo "${_components[@]}")
# shellcheck disable=SC1091,SC2154
sed_expr=$(startdir=$here/packages/agros-hyprland-settings; . "$startdir/PKGBUILD"; echo "$_execs_sed")
((${#comps[@]})) && [[ -n $sed_expr ]] || fail "the PKGBUILD's _components or _execs_sed not read"
for c in "${comps[@]}"; do
    [[ -e $t/dots/${c%%|*} ]] || fail "Caelestia's dots at the pin have no ${c%%|*} (package() copies it)"
done
execs=$t/dots/hypr/hyprland/execs.lua
[[ -f $execs ]] || fail "Caelestia's dots at the pin have no hypr/hyprland/execs.lua"
out=$(sed "$sed_expr" "$execs")
grep -q 'hl.exec_cmd("~/.local/bin/caelestia-start")' <<<"$out" ||
    fail "package()'s change to execs.lua doesn't fit the pinned dots: their shell's start not found"
! grep -q gammastep <<<"$out" || fail "package()'s change to execs.lua doesn't fit the pinned dots: their night light still started"
echo "ok dots-pin"
