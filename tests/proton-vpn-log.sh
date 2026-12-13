#!/usr/bin/env bash
# Proton VPN's daemon drop-in keeps the daemon's warnings and errors in the journal while it drops its "Possibly lost N
# samples" lines: the daemon writes every level to stderr with no <N> prefix, so the journal files all of it at the
# unit's level, info, and LogLevelMax=notice threw its warnings, errors and tracebacks away with the noise
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
f=$here/system/proton-vpn/agros-log.conf
# (where the daemon is installed: its warning as the journal gets it, no <N> priority prefix in front)
if python3 -I -c 'import proton.vpn.logging' 2>/dev/null; then
    line=$(cd "$t" && HOME=$t python3 -I -c '
from proton.vpn import logging as L
L.config(filename="t")
L.getLogger("x").warning("boom")' 2>&1 | grep boom) || fail "no warning line from the daemon's logger"
    [[ $line != '<'[0-7]'>'* ]] || skipped "the daemon prefixes its priority now"
else
    skipped "no proton-vpn-daemon"
fi
# (a level cap at or below notice drops every line of a daemon that writes them all at info)
if grep -qE '^[[:space:]]*LogLevelMax=(emerg|alert|crit|err|warning|notice|[0-5])[[:space:]]*$' "$f"; then
    fail "the drop-in caps the daemon's journal at notice: its warnings and errors (all filed as info) are dropped too"
fi
grep -qE '^LogFilterPatterns=~.*Possibly lost' "$f" || fail "the drop-in doesn't drop the \"Possibly lost\" lines"
echo "ok proton-vpn-log"
