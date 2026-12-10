#!/usr/bin/env bash
# agros-users: the accounts AgrOS counts (UID 1000 up, a login shell; not a system one, nor nologin), each with whether
# it's an administrator (wheel); changing that only as root; a login name that can't be one, or taken, refused before
# anything's asked; your own account, or one not counted, never removed; adding and removing only by an administrator
# (said before anything's asked), a full name given passed on; Settings' People page offers them to administrators only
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
# Not an administrator (rui): refused before anything's asked or sudo runs
stub sudo 'echo "$*" >>'"$t"'/sudo'
stub id 'case $1 in -u) echo 1001 ;; *) echo rui ;; esac'
stub getent 'exit 2'
out=$(PATH=$t/bin:$PATH u add bea 2>&1 </dev/null) && fail "a non-administrator could add someone: $out"
[[ $out == *"Only an administrator"* && $out != *"full name"* ]] || fail "a non-administrator's add not refused first: $out"
out=$(PATH=$t/bin:$PATH u remove anna 2>&1 </dev/null) && fail "a non-administrator could remove someone: $out"
[[ $out == *"Only an administrator"* && ! -e $t/sudo ]] || fail "a non-administrator's remove not refused first: $out"
# An administrator (anna) adding Bea: her full name on the account (its : taken out), not an administrator
stub id 'case $1 in -u) echo 1000 ;; *) echo anna ;; esac'
out=$(PATH=$t/bin:$PATH u add bea 2>&1 <<<$'Bea: Costa\nn') || fail "an administrator couldn't add someone: $out"
[[ $(head -1 "$t/sudo") == "useradd -m -c Bea Costa bea" ]] || fail "add's useradd: $(cat "$t/sudo")"
rm "$t/sudo"
out=$(PATH=$t/bin:$PATH u add bea 2>&1 <<<$'\ny') || fail "adding with no full name: $out"
[[ $(head -1 "$t/sudo") == "useradd -m -G wheel bea" ]] || fail "add with no full name: $(cat "$t/sudo")"
# Settings' People page: Add and Remove for an administrator; for anyone else one line saying an administrator does it
rows() {
    USER=$1 AGROS_PASSWD=$t/passwd AGROS_GROUP=$t/group python3 -I - "$here" <<'P'
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("ds", f"{sys.argv[1]}/.local/bin/dots-settings")
ds = importlib.util.module_from_spec(importlib.util.spec_from_loader("ds", loader))
loader.exec_module(ds)
print(*(s["key"] for g in ds.users_groups({"title": "People", "from": "users"}) for s in g["settings"]))
P
}
[[ $(rows anna) == "users.anna.admin users.rui.admin users.add users.remove" ]] || fail "an administrator's People page: $(rows anna)"
[[ $(rows rui) == "users.anna.admin users.rui.admin users.admin_only" ]] || fail "a non-administrator's People page: $(rows rui)"
echo "ok agros-users"
