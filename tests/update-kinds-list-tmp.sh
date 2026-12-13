#!/usr/bin/env bash
# update-kinds --list stopped at its time limit (update-apps' "timeout 10m update-kinds --list", a list that never
# answers) leaves no folder in /tmp: its agros-list.XXXXXX was removed only at its end, so each check that timed out
# left one (tests/update-check-timeout.sh left two a run)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/home" "$t/tmp"
stub checkupdates 'exit 2'
for c in flatpak notify-send pacman fwupdmgr rustup npm pipx uv cargo; do stub "$c" 'exit 2'; done
stub curl 'exit 7'
# (the AUR's list never answering)
stub paru '[ "$1" = -Qua ] && exec sleep 20; true'
rc=0
HOME=$t/home TMPDIR=$t/tmp PATH=$t/bin:$PATH timeout 3 "$here/.local/bin/update-kinds" --list >/dev/null 2>&1 || rc=$?
((rc == 124)) || fail "update-kinds --list didn't wait on the AUR's list (exit $rc): recheck this test"
sleep 0.2
[[ -z $(ls -A "$t/tmp") ]] || fail "left in /tmp once stopped: $(ls -A "$t/tmp")"
echo "ok update-kinds-list-tmp"
