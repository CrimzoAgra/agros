#!/usr/bin/env bash
# update-apps --check-now (the Super menu's button) and --check (the 6-hourly check) end when a package list never
# answers (paru -Qua, flatpak remote-ls: no time limit of their own), as Settings' Updates page's list does (timeout
# 10m): else the button spins for good, and update-check.service hangs, taking every later check of the session with it
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
export AGROS_POWER_SUPPLY=$t/ps
mkdir -p "$t/home/.cache" "$t/run"
stub checkupdates 'exit 2'
stub findmnt 'echo btrfs'
stub quickshell 'exit 0'
stub id 'echo users wheel'
stub systemctl 'exit 3'
stub pacman 'true'
stub flatpak 'true'
stub curl 'exit 7'
for c in fwupdmgr rustup npm pipx; do stub "$c" 'exit 2'; done
stub notify-send 'true'
stub gdbus 'exec sleep 5'
stub qs 'true'
# (the AUR list never answering: a stalled connection; 40 s here stands for "for good")
stub paru '[ "$1" = -Qua ] && exec sleep 40; true'
# (every time limit of 5 minutes or more is 3 s here: the page's 10m, any the fix gives these checks)
# shellcheck disable=SC2016  # (expanded by the stand-in)
stub timeout 'o=(); while [[ $1 == -* ]]; do o+=("$1"); shift; done; d=$1; shift
s=${d%[smhd]}; case $d in *m) s=$((s * 60)) ;; *h) s=$((s * 3600)) ;; *d) s=$((s * 86400)) ;; esac
((s >= 300)) && d=3; exec /usr/bin/timeout "${o[@]}" "$d" "$@"'
run() { HOME=$t/home XDG_CACHE_HOME=$t/home/.cache XDG_RUNTIME_DIR=$t/run PATH=$t/bin:$PATH \
    /usr/bin/timeout 20 "$here/.local/bin/update-apps" "$1" >/dev/null 2>&1; }
rc=0; run --check-now || rc=$?
[[ $rc != 124 ]] || fail "update-apps --check-now still waiting on a list that never answers after 20 s (the Super menu's button spins for good)"
rc=0; run --check || rc=$?
[[ $rc != 124 ]] || fail "update-apps --check still waiting on a list that never answers after 20 s (update-check.service hangs, no later check)"
echo "ok update-check-timeout"
