#!/usr/bin/env bash
# The password Settings' Updates asks for once (update-apps' AGROS_ASKPASS_FILE, the login password in plain text) is
# kept for the system and AUR part alone, the only one that uses sudo: not still there, named in the environment, while
# the steps after it run third-party code as you (npm install -g's package scripts, cargo, uv, pipx, AppImages): one
# bad package there read it and had root
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
export AGROS_POWER_SUPPLY=$t/ps
mkdir -p "$t/home/.cache" "$t/run"
stub findmnt 'echo btrfs'
stub quickshell 'exit 0'
stub id 'echo users wheel'
stub systemctl 'exit 3'
stub pacman 'true'
stub paru 'true'
stub flatpak 'true'
stub curl 'exit 7'
stub fwupdmgr 'exit 2'
stub systemd-inhibit 'while [ "${1#--}" != "$1" ]; do shift; done; exec "$@"'
# (sudo wanting a password, the dialog giving the right one)
stub sudo 'case "$1" in -n) exit 1 ;; -S) read -r p; [ "$p" = secret ] ;; esac'
stub zenity 'echo secret'
# (a developer tool of yours with an update: npm's prefix in your home; its install runs the package's own scripts,
# here one that looks for the run's password)
# shellcheck disable=SC2016  # (expanded by the stand-in)
stub npm 'case "$1 $2" in
    "config get") echo "$HOME/.npm-global" ;;
    "outdated -g") echo "{\"some-cli\":{\"current\":\"1.0.0\",\"latest\":\"1.0.1\"}}" ;;
    "install -g") { echo "env: ${AGROS_ASKPASS_FILE:-}"; cat "${AGROS_ASKPASS_FILE:-/nonexistent}" 2>/dev/null; for f in "$XDG_RUNTIME_DIR"/update-apps-pass.*; do cat "$f" 2>/dev/null; done; } >>"'"$t"'/seen" ;;
esac; exit 0'
XDG_RUNTIME_DIR=$t/run HOME=$t/home XDG_STATE_HOME=$t/state XDG_CACHE_HOME=$t/home/.cache PATH=$t/bin:$PATH \
    "$here/.local/bin/update-apps" </dev/null >"$t/out" 2>&1 || true
grep -q 'env:' "$t/seen" 2>/dev/null || fail "the developer tools' step didn't run (the test's setup): $(tail -5 "$t/out")"
! grep -qx secret "$t/seen" || fail "the run's password readable by npm's package scripts in the developer tools' step: $(cat "$t/seen")"
[[ $(grep '^env:' "$t/seen") == "env: " ]] || fail "the password file still named in the environment of the steps after the system's: $(cat "$t/seen")"
[[ -z $(ls -A "$t/run") ]] || fail "the run's password left behind: $(ls -A "$t/run")"
echo "ok update-apps-password"
