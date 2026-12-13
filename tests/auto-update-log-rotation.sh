#!/usr/bin/env bash
# auto-update's log rotation from a second run beside the boot's (Settings' Updates' --pre-update or --watch-boots, while
# the boot's run still builds AUR apps or updates Flatpaks) must not cut the boot's run off its log: it writes to the
# file it opened, and a rotation that renames a new file over it sends the rest of the boot's run to a deleted file
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/au" "$t/pac/local"
sed -e "s|/var/lib/auto-update|$t/au|g" -e "s|/var/lib/pacman|$t/pac|g" -e "s|/var/log/auto-update.log|$t/log|g" \
    -e "s|/usr/lib/agros/boot-trial|$t/no-boot-trial|g" -e "s|/usr/lib/agros/bin/|$here/.local/bin/|g" \
    "$here/packages/agros-system/auto-update" >"$t/auto-update"
chmod +x "$t/auto-update"
# (the root not an overlay; modprobe and chgrp harmless)
stub findmnt 'echo btrfs'
stub modprobe 'exit 0'
export PATH=$t/bin:$PATH
# The boot's run: its header written, the log held open as its exec >> holds it, still running
printf '===== boot run =====\nsynced\n' >"$t/log"
exec 7>>"$t/log"
# Settings' Updates' step beside it
"$t/auto-update" --watch-boots >/dev/null 2>&1 || true
# The boot's run goes on writing (its AUR builds' result, the Flatpaks, "done")
echo "AUR: built, installed at shutdown: caelestia" >&7
exec 7>&-
grep -q '^AUR: built' "$t/log" ||
    fail "the boot's run's output after a --watch-boots beside it went to a deleted file: $(cat "$t/log")"
echo "ok auto-update-log-rotation"
