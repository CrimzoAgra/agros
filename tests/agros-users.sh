#!/usr/bin/env bash
# agros-users: the accounts AgrOS counts (UID 1000 up, a login shell; not a system one, nor nologin), each with whether
# it's an administrator (wheel); changing that only as root; a login name that can't be one, or taken, refused before
# anything's asked; your own account, or one not counted, never removed
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
printf '%s\n' 'root:x:0:0::/root:/bin/bash' 'anna:x:1000:1000:Anna Silva,,,:/home/anna:/bin/bash' \
    'rui:x:1001:1001::/home/rui:/usr/bin/fish' 'svc:x:1002:1002::/var/svc:/usr/bin/nologin' \
    'nobody:x:65534:65534::/:/usr/bin/nologin' >"$t/passwd"
printf '%s\n' 'wheel:x:998:anna' 'users:x:100:anna,rui' >"$t/group"
u() { AGROS_PASSWD=$t/passwd AGROS_GROUP=$t/group bash "$here/.local/bin/agros-users" "$@"; }
[[ $(u list) == $'anna\tAnna Silva\tyes\nrui\t\tno' ]] || fail "list: $(u list)"
[[ $(u is-admin anna) == true && $(u is-admin rui) == false ]] || fail "is-admin"
((EUID == 0)) || { out=$(u admin rui true 2>&1) && fail "admin changed without root: $out"; }
out=$(u admin svc true 2>&1) && fail "a system account made an administrator: $out"
out=$(u add 'Bad Name' 2>&1 </dev/null) && fail "a login name with a space accepted"
[[ $out == *"can't be a login name"* ]] || fail "a bad login name not said: $out"
stub getent '[[ $2 == anna ]]'
out=$(PATH=$t/bin:$PATH u add anna 2>&1 </dev/null) && fail "a taken login name accepted"
[[ $out == *"already an account"* ]] || fail "a taken name not said: $out"
stub id 'echo anna'
out=$(PATH=$t/bin:$PATH u remove anna 2>&1 </dev/null) && fail "your own account removable"
[[ $out == *"your own account"* ]] || fail "removing yourself not said: $out"
out=$(u remove svc 2>&1 </dev/null) && fail "a system account removable"
echo "ok agros-users"
