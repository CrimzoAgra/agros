#!/usr/bin/env bash
# The wait after an update rolled itself back (the system's updates held N days, longer after a second rollback in a
# row) is said the same in the three places that know it: auto-update holds it, agros-check and the manual tell the user.
# One changed alone, the user is told a date the update doesn't keep
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
held=$(grep -m1 -oE '\(\(n > 1 \? [0-9]+ : [0-9]+\)\)' "$here/packages/agros-system/auto-update") ||
    fail "auto-update: its rollback wait (n > 1 ? A : B) not found"
second=$(sed -E 's/.*\? ([0-9]+) : ([0-9]+).*/\1/' <<<"$held")
first=$(sed -E 's/.*\? ([0-9]+) : ([0-9]+).*/\2/' <<<"$held")
told=$(grep -m1 -oE '== 1 \]\] && echo [0-9]+ \|\| echo [0-9]+' "$here/.local/bin/agros-check") ||
    fail "agros-check: its rollback wait (echo A || echo B) not found"
[[ $told == "== 1 ]] && echo $first || echo $second" ]] ||
    fail "agros-check says '$told', auto-update holds $first days ($second after a second rollback)"
grep -qE "wait $first days \($second after a second" "$here/manual/12-updates.md" ||
    fail "manual/12-updates.md doesn't say the wait auto-update holds: $first days ($second after a second)"
echo "ok rollback-wait"
