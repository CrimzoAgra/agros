#!/usr/bin/env bash
# "A regular account" (UID 1000 up to 60000, a login shell) is decided the same in agros-each-user (who an update's
# hooks run for) and agros-users (the accounts Settings lists): one widened alone, an account Settings shows would get
# no update of its links and configs, or the hooks would run for one it doesn't show
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
pred() { grep -oE "\\\$3 >= [0-9]+ && \\\$3 < [0-9]+ && \\\$7 !~ /[^/]*/" "$here/.local/bin/$1" | sort -u; }
a=$(pred agros-each-user) b=$(pred agros-users)
[[ -n $a && $(wc -l <<<"$a") == 1 ]] || fail "agros-each-user: its regular-account test not found once ($a)"
[[ $a == "$b" ]] || fail "agros-each-user decides '$a', agros-users '$b'"
echo "ok each-user-accounts"
