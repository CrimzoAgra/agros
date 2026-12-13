#!/usr/bin/env bash
# update-apps --check: an AUR app held for review (its AUR maintainers changed: auto-update-aur's guard) is one
# Settings' "Update all" never installs (held_aur, --ignore). The check offering it alone, "1 update available" with
# "Update now", offered an update that can't happen; and as every update forgets what was announced, again 6 hours
# after each one, for good
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
export AGROS_POWER_SUPPLY=$t/ps
mkdir -p "$t/bin" "$t/home/.cache" "$t/run" "$t/au"
stub checkupdates 'exit 2'  # (no repo update)
stub findmnt 'echo btrfs'
stub quickshell 'exit 0'
stub systemctl 'exit 3'
stub id 'echo users wheel'
stub pacman 'case "$1" in -Qm) echo "foo 1-1" ;; esac; true'
stub paru 'case "$*" in *-Qua*) echo "foo 1-1 -> 2-1" ;; esac; true'
stub flatpak 'true'
for c in fwupdmgr rustup npm pipx; do stub "$c" 'exit 2'; done
stub gdbus 'exec sleep 60'
stub notify-send 'echo "$*" >>'"$t"'/notified'
echo "foo malloryb: 1-1" >"$t/au/aur-maintainer-changed"
as_user() { HOME=$t/home XDG_CACHE_HOME=$t/home/.cache XDG_RUNTIME_DIR=$t/run AUTO_UPDATE_DIR=$t/au PACMAN_DB_DIR=$t/no-db \
    PATH=$t/bin:$PATH "$@"; }
# (what "Update all" does with it: left out, said)
grep -q "aur	foo" <<<"$(as_user "$here/.local/bin/update-apps" --list)" || skipped "the held AUR app isn't listed at all"
as_user "$here/.local/bin/update-apps" --check
[[ ! -s $t/notified ]] || fail "an AUR update held for review offered as \"Update now\", which never installs it: $(cat "$t/notified")"
echo "ok update-apps-held-aur"
