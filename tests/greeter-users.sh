#!/usr/bin/env bash
# The login screen's person pill: shown with more than one account, and with one when the last account to log in (the
# theme's) is gone (deleted or renamed: its name kept, every login failed, and nothing to pick the one left). Its
# visible expression run by node. The accounts shown by their full names (GECOS), logged in with their login names, and
# the Caps Lock hint read from the keyboards' lights
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
qml=$here/.local/share/caelestia-greeter/shell.qml
command -v node >/dev/null || { echo "ok greeter-users (SKIPPED: no node)"; exit 0; }
expr=$(sed -n '/^                id: userPill$/,/^            }$/p' "$qml" | sed -n 's/^ *visible: //p')
[[ -n $expr ]] || fail "the person pill's visible not found in shell.qml"
out=$(node -e "const shown = (users, user) => { const root = { users, user }; return $expr; };
console.log([shown([], 'a'), shown(['a'], 'a'), shown(['a', 'b'], 'a'), shown(['b'], 'a'), shown(['b'], '')].join(' '))")
[[ $out == "false false true true true" ]] || fail "the person pill shown (none; one, its own; two; one, another's; one, none's): $out"
# Full names: GECOS's first field, "" with none; system accounts and ones with no login shell left out
fn=$(sed -n '/^    function accounts(text: string): var {$/,/^    }$/p' "$qml" | sed 's/(text: string): var {/(text) {/')
[[ -n $fn ]] || fail "accounts not found in shell.qml"
out=$(node -e "$fn
console.log(JSON.stringify(accounts(process.argv[1])))" $'root:x:0:0::/root:/bin/bash\nana:x:1000:1000:Ana Silva,,,:/home/ana:/bin/fish
bo:x:1001:1001::/home/bo:/bin/bash\nsvc:x:1002:1002:Service:/:/usr/bin/nologin\nnobody:x:65534:65534:Nobody:/:/bin/sh\n')
[[ $out == '[{"login":"ana","name":"Ana Silva"},{"login":"bo","name":""}]' ]] || fail "the accounts and their full names: $out"
# ...shown by them, the login name where there's none; the login name the one logged in with
grep -q 'text: root.shownName(root.user)' "$qml" && grep -q 'label: root.shownName(root.user)' "$qml" ||
    fail "the account shown by its login name, not its full name"
grep -q 'root.chooseUser(root.users\[i\]);' "$qml" || fail "the account list's pick isn't the login name"
grep -q 'Greetd.createSession(user);' "$qml" || fail "the session not created for the login name"
# Caps Lock: any keyboard's light on
fn=$(sed -n '/^    function capsOn(text: string): bool {$/,/^    }$/p' "$qml" | sed 's/(text: string): bool {/(text) {/')
[[ -n $fn ]] || fail "capsOn not found in shell.qml"
out=$(node -e "$fn
console.log([capsOn(''), capsOn('0\\n'), capsOn('0\\n1\\n'), capsOn('255')].join(' '))")
[[ $out == "false false true true" ]] || fail "Caps Lock read from the lights (none; off; one of two on; 255): $out"
grep -q 'text: root.message || (root.capsLock ? "Caps Lock is on" : "")' "$qml" || fail "the Caps Lock hint isn't shown"
echo "ok greeter-users"
