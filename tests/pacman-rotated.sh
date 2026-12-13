#!/usr/bin/env bash
# pacman-rotated: pacman.conf with each mirror list it includes taken with its first mirror last (pacman doesn't go on
# to the next mirror when a list's signature fails); other Includes and the lists themselves left as they were
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/etc" "$t/out"
printf '%s\n' '# ranked' 'Server = https://bad/$repo' 'Server = https://good/$repo' '#Server = https://off/$repo' >"$t/etc/mirrorlist"
printf '%s\n' '[options]' "Include = $t/etc/agros-gate.conf" '[core]' "Include = $t/etc/mirrorlist" '[extra]' "Include = $t/etc/mirrorlist" >"$t/etc/pacman.conf"
: >"$t/etc/agros-gate.conf"
cp "$t/etc/mirrorlist" "$t/before"
"$here/.local/bin/pacman-rotated" "$t/etc/pacman.conf" "$t/out/pacman.conf"
[[ $(grep -c "^Include = $t/out/mirrorlist.rotated$" "$t/out/pacman.conf") == 2 ]] && grep -qx "Include = $t/etc/agros-gate.conf" "$t/out/pacman.conf" ||
    fail "the mirror lists not swapped for their rotated copies (the rest kept): $(cat "$t/out/pacman.conf")"
[[ $(grep '^Server' "$t/out/mirrorlist.rotated" | paste -sd' ') == 'Server = https://good/$repo Server = https://bad/$repo' ]] ||
    fail "the first mirror not taken last: $(cat "$t/out/mirrorlist.rotated")"
cmp -s "$t/before" "$t/etc/mirrorlist" || fail "the mirror list itself changed"
echo "ok pacman-rotated"
