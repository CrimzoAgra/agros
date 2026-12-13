#!/usr/bin/env bash
# The Scroll Lock icon (patch.py's scroll_lock) puts the overlay's own LockStatus.qml in place of Caelestia's whole
# file, checked only for three words (its Caps and Num Lock icons there, no ScrollLock). Anything else upstream changes
# in that file (a fix, a new property StatusIcons.qml sets on it) is dropped without a word, "Patched" said. The
# four windows' whole files (split_windows) are checked against the fingerprints of the upstream files they were made
# from (SPLIT_INPUTS); this one should be too: a Caelestia whose LockStatus.qml changed skips the feature, said
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
src=/etc/xdg/quickshell/caelestia
f=modules/bar/components/status/LockStatus.qml
[[ -f $src/$f ]] || { echo "skip audit3-upstream-patch-lockstatus (Caelestia not installed)"; exit 0; }
stub dots-settings 'echo "{}"'
cp -R "$src" "$t/src"
# An upstream change inside the file that keeps the three words: a property of its own (one StatusIcons could set)
sed -i 's|^    property real gap: |    property bool upstreamProbe: true // upstream: a change of its own\n&|' "$t/src/$f"
grep -q upstreamProbe "$t/src/$f" || fail "test setup: LockStatus.qml's gap property not found"
cp -as "$t/src" "$t/dst"
out=$(DOTS_SETTINGS=$t/bin/dots-settings python3 "$here/.local/share/caelestia-overlay/patch.py" "$t/src" "$t/dst" 2>&1) || true
grep -q '^Traceback' <<<"$out" && fail "patch.py crashed: $(tail -3 <<<"$out")"
if grep -q '^Patched: Scroll Lock icon$' <<<"$out" && ! grep -q upstreamProbe "$t/dst/$f"; then
    fail "Caelestia's changed LockStatus.qml written over by the overlay's, its change dropped and nothing said (scroll_lock)"
fi
echo "ok caelestia-lockstatus-guard"
