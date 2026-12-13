#!/usr/bin/env bash
# The password Updates' and the welcome's dialogs take, checked first by pam_unix's helper (unix_chkpwd), which counts no
# failure: wrong (its 7), sudo never asked (sudo -S counted two failures for each, two typos locked the account); right,
# or an answer it can't give (an LDAP account), sudo's own check makes the time stamp
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
stub sudo 'echo "sudo $*" >>'"$t"'/calls; read -r p; [ "$p" = secret ]'
printf '#!/bin/sh\nIFS= read -r -d "" p; echo "chk $*" >>%s/calls; [ "$p" = secret ] && exit 0; exit ${CHK_RC:-7}\n' "$t" >"$t/chk"
chmod +x "$t/chk"
check() { AGROS_CHKPWD=$t/chk PATH=$t/bin:$PATH "$here/.local/bin/sudo-password" <<<"$1"; }
check wrong && fail "a wrong password taken"
grep -q '^sudo' "$t/calls" && fail "sudo asked with a wrong password (each counts twice toward the lock): $(cat "$t/calls")"
grep -qx "chk $(id -un) nonull" "$t/calls" || fail "not checked by the helper for this account: $(cat "$t/calls")"
: >"$t/calls"
check secret || fail "the right password refused"
grep -qx 'sudo -S -p  -v' "$t/calls" || fail "sudo's time stamp not made with the right one: $(cat "$t/calls")"
: >"$t/calls"
CHK_RC=9 check wrong && fail "a wrong password taken when the helper can't check it"
grep -q '^sudo' "$t/calls" || fail "sudo not left to check what the helper couldn't"
# (no helper: sudo's check alone)
AGROS_CHKPWD=$t/none PATH=$t/bin:$PATH "$here/.local/bin/sudo-password" <<<secret || fail "no helper: the right password refused"
echo "ok sudo-password"
