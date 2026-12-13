#!/usr/bin/env bash
# auto-update's pacman.conf repair note (pacman-conf-repaired, said by agros-check after login) must survive the boot's
# own restart with AgrOS's new update code (update-first: exec "$0" with AGROS_SELF_UPDATED=1, which runs conf_repair
# again in the same boot): the second run, finding nothing to repair, took the note before anyone logged in
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
r=$t/root
export AGROS_ROOT=$r
pacdb=$t/pac au=$t/au
mkdir -p "$r/etc" "$pacdb/local/agros-system-r100.abc1234-1" "$au"
cp "$here/packages/agros-system/agros-system.install" "$pacdb/local/agros-system-r100.abc1234-1/install"
eval "$(sed -n '/^conf_lacks() {$/,/^}$/p; /^conf_repair() {$/,/^}$/p' "$here/packages/agros-system/auto-update")"
declare -F conf_repair >/dev/null || fail "auto-update has no conf_repair"
# (a pacman.conf.pacnew merged whole: the gate's Include and [agros] gone)
printf '%s\n' '[options]' 'Architecture = auto' '' '[core]' 'Include = /etc/pacman.d/mirrorlist' >"$r/etc/pacman.conf"
# The boot's first run repairs it and notes it
unset AGROS_SELF_UPDATED
conf_repair >/dev/null
[[ -s $au/pacman-conf-repaired ]] || fail "the first run didn't note the repair"
# ...then installs AgrOS's update code first and starts again with it, the same boot (as auto-update's exec does)
AGROS_SELF_UPDATED=1 conf_repair >/dev/null
[[ -s $au/pacman-conf-repaired ]] ||
    fail "the boot's restart with AgrOS's new update code took the repair's note before any login: agros-check never says pacman.conf was repaired"
echo "ok auto-update-conf-note"
