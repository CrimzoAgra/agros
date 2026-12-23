#!/usr/bin/env bash
# us-wording (agros-scripts' drop-in for gvfs's service): an English other than US gets US wording ("Trash", not en_GB's
# "Wastebasket"); US English, other languages and a LANGUAGE you set are left alone. The drop-in runs the same command
# as the service it replaces
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
got() { env -u LC_ALL -u LC_MESSAGES -u LANGUAGE LANG="$1" ${2:+LANGUAGE=$2} "$here/.local/bin/us-wording" sh -c 'echo "${LANGUAGE:-none}"'; }
[[ $(got en_GB.UTF-8) == en_US:en ]] || fail "British English not switched to US wording"
[[ $(got en_AU.UTF-8) == en_US:en ]] || fail "Australian English not switched to US wording"
[[ $(got en_US.UTF-8) == none ]] || fail "US English changed"
[[ $(got pt_PT.UTF-8) == none ]] || fail "Portuguese switched to English"
[[ $(got en_GB.UTF-8 pt_PT) == pt_PT ]] || fail "a LANGUAGE you set overridden"
[[ $(LC_MESSAGES=pt_PT.UTF-8 LANG=en_GB.UTF-8 "$here/.local/bin/us-wording" sh -c 'echo "${LANGUAGE:-none}"') == none ]] ||
    fail "messages in Portuguese (LC_MESSAGES) switched to English"
# The drop-in: the service's own command, through us-wording (checked against the installed units when there)
d=$here/packages/agros-scripts
conf=gvfs-us-wording.conf unit=gvfs-daemon.service
mine=$(grep '^ExecStart=/usr/lib/agros/bin/us-wording ' "$d/$conf" | sed 's|^ExecStart=/usr/lib/agros/bin/us-wording ||')
[[ -n $mine ]] && grep -qx 'ExecStart=' "$d/$conf" || fail "$conf doesn't replace the service's command with us-wording's"
grep -q "$conf" "$d/PKGBUILD" || fail "$conf not installed by agros-scripts"
if [[ -f /usr/lib/systemd/user/$unit ]]; then
    [[ $(grep '^ExecStart=' "/usr/lib/systemd/user/$unit") == "ExecStart=$mine" ]] ||
        fail "$unit's command changed upstream: $conf runs $mine"
fi
echo "ok us-wording"
