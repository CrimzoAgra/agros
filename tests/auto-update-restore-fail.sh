#!/usr/bin/env bash
# auto-update's recovery of an install cut off (recover -> restore): pacman's lists that can't be put back (a full disk,
# an I/O error) must leave the install marked unfinished and the kept copies in place, so the next boot or install tries
# again; dropped, pacman stays on lists newer than its packages (the partial upgrade the copies are kept to prevent)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
au=$t/au pacdb=$t/pac prev=$t/au/prev
mkdir -p "$prev" "$au/copied" "$pacdb/sync"
eval "$(sed -n '/^restore() {$/,/^}$/p; /^settled() {/p; /^recover() {$/,/^}$/p' "$here/packages/agros-system/auto-update" |
    sed -e 's|/var/lib/pacman|$pacdb|g')"
declare -F recover >/dev/null && declare -F restore >/dev/null || fail "auto-update has no recover/restore"
# An install cut off: pacman's own list the download's, the one from before kept aside
echo new >"$pacdb/sync/core.db"
echo old >"$prev/core.db"
: >"$au/installing"
# The copy back fails (the disk full)
cp() { return 1; }
recover >/dev/null 2>&1 || true
unset -f cp
[[ $(cat "$pacdb/sync/core.db") == new ]] || fail "the stand-in failure didn't stop the copy"
[[ -e $au/installing && -f $prev/core.db ]] ||
    fail "a restore that couldn't put pacman's lists back dropped the unfinished mark ($([[ -e $au/installing ]] && echo kept || echo gone)) and the kept lists ($([[ -f $prev/core.db ]] && echo kept || echo gone)): pacman left on the newer lists, never tried again"
echo "ok auto-update-restore-fail"
