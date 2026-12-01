#!/usr/bin/env bash
# us-wording (thunar, and agros-scripts' drop-ins for Thunar's and gvfs's services): an English other than US gets US
# wording ("Trash", not en_GB's "Wastebasket"); US English, other languages and a LANGUAGE you set are left alone. The
# drop-ins run the same commands as the services they replace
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
# thunar: the real one, through us-wording, with its arguments
grep -qx 'exec "$(dirname "$(readlink -f "$0")")/us-wording" /usr/bin/thunar "$@"' "$here/.local/bin/thunar" ||
    fail "thunar doesn't run /usr/bin/thunar through us-wording"
# The drop-ins: the services' own commands, through us-wording (checked against the installed units when there)
d=$here/packages/agros-scripts
for pair in "thunar-us-wording.conf thunar.service" "gvfs-us-wording.conf gvfs-daemon.service"; do
    read -r conf unit <<<"$pair"
    mine=$(grep '^ExecStart=/usr/lib/agros/bin/us-wording ' "$d/$conf" | sed 's|^ExecStart=/usr/lib/agros/bin/us-wording ||')
    [[ -n $mine ]] && grep -qx 'ExecStart=' "$d/$conf" || fail "$conf doesn't replace the service's command with us-wording's"
    grep -q "$conf" "$d/PKGBUILD" || fail "$conf not installed by agros-scripts"
    if [[ -f /usr/lib/systemd/user/$unit ]]; then
        [[ $(grep '^ExecStart=' "/usr/lib/systemd/user/$unit") == "ExecStart=$mine" ]] ||
            fail "$unit's command changed upstream: $conf runs $mine"
    fi
done
echo "ok us-wording"
