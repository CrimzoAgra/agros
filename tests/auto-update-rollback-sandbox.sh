#!/usr/bin/env bash
# The tests that run the boot's update (auto-update) in a throwaway root rewrite every AgrOS program it starts by its
# installed path: none runs the machine's own. /usr/lib/agros/boot-rollback wasn't: auto-update-install.sh's boot runs
# (52 a run) started the installed one's "prune" on an AgrOS machine (as root it mounts the disk and deletes old roots)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
au=$here/packages/agros-system/auto-update
mapfile -t progs < <(sed '/^ *#/d' "$au" | grep -oE '/usr/(lib|share)/agros/[A-Za-z0-9_./-]+' | sort -u)
((${#progs[@]})) || fail "no AgrOS path in auto-update: recheck this test"
bad=()
for p in "${progs[@]}"; do
    [[ $p == /usr/lib/agros/bin/* || $p == /usr/lib/agros/bin ]] && continue  # (rewritten as a folder: s|/usr/lib/agros/bin/|...|)
    grep -qF "s|$p" "$here/tests/auto-update-install.sh" || bad+=("$p")
done
((${#bad[@]} == 0)) || fail "auto-update-install.sh runs the machine's own: ${bad[*]}"
echo "ok auto-update-rollback-sandbox"
