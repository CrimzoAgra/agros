#!/usr/bin/env bash
# What Settings → AgrOS's account buttons say, run there with no terminal: Restore with no USB stick doesn't first
# promise "you sign in to each app instead" (with no terminal it can't, and says so on the next line) nor name its
# file; Save with apps open names them as the app menu does (Discord, Code Editor), not by their processes (equibop,
# codium, protonvpn-app)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
stub lsblk 'exit 0'
stub flatpak 'exit 0'
stub pgrep 'case "$*" in *equibop* | *codium* | *protonvpn-app*) echo 4242 ;; *) exit 1 ;; esac'
run() { HOME=$t XDG_STATE_HOME=$t/state PATH=$t/bin:$PATH "$here/.local/bin/agros-personal" "$@" </dev/null 2>&1; }
out=$(run) && fail "a restore with nothing to restore said it worked: $out"
grep -q "sign in to each app instead" <<<"$out" && fail "Settings' Restore, no stick: promises signing in, then can't: $out"
grep -q "dotfiles-personal" <<<"$out" && fail "Settings' Restore, no stick: names its file: $out"
mkdir -p "$t/stick"
out=$(run --save "$t/stick") && fail "saved with apps open: $out"
grep -qE "equibop|codium|protonvpn-app" <<<"$out" && fail "Save names apps by their processes: $out"
grep -q "Discord" <<<"$out" || fail "Save doesn't name Discord as the app menu does: $out"
echo "ok personal-messages"
