#!/usr/bin/env bash
# The user units a package enables for every account (linked into a user target's wants) skip system accounts
# (ConditionUser=!@system): the login screen's own account (greeter, HOME=/) gets a user manager too, and ran them at
# every boot: flatpak-apps and app-names failed ("Permission denied: '//.local'"), agros-links logged a mkdir error per
# program, agros-drives tried to mount the internal drives for it
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
n=0
for pkg in "$here"/packages/*/PKGBUILD; do
    dir=${pkg%/PKGBUILD}
    grep -q 'systemd/user/.*\.target\.wants' "$pkg" || continue
    # (the units on a line linking into a user target's wants, or in the list of a loop that does)
    units=$(grep -E 'systemd/user/[^ ]*\.target\.wants/|^ *for u in ' "$pkg" |
        grep -oE '[A-Za-z0-9@_.-]+\.(service|path|timer)' | sort -u || true)
    for u in $units; do
        [[ -f $dir/$u ]] || continue
        n=$((n + 1))
        grep -qx 'ConditionUser=!@system' "$dir/$u" ||
            fail "${dir##*/}/$u is enabled for every account but has no ConditionUser=!@system (it runs for greeter too)"
    done
done
((n > 0)) || fail "no globally enabled user unit found: this test no longer reads the PKGBUILDs right"
echo "ok user-units-system-accounts"
