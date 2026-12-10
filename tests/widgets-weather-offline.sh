#!/usr/bin/env bash
# The desktop weather widget offline: a fetch that gets no answer says OFFLINE (it said LOADING for as long as the
# network was down), and the first one that gets through clears it; its get run by node with a stand-in request
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
qml=$here/.config/quickshell/widgets/shell.qml
grep -qF ': root.city.endsWith(" ?") ? "NOT FOUND" : root.offline ? "OFFLINE" : "LOADING"' "$qml" ||
    fail "the widget doesn't say OFFLINE when a fetch got no answer"
command -v node >/dev/null || { skipped "no node: the widget's get not run"; echo "ok widgets-weather-offline"; exit 0; }
fn=$(sed -n '/^    function get(url: string, cb: var): void {$/,/^    }$/p' "$qml" | sed 's/(url: string, cb: var): void {/(url, cb) {/')
[[ -n $fn ]] || fail "the widget's get not found"
# shellcheck disable=SC2016  # (node's own ${...})
seq=$(node -e "const root = { offline: false }, console = { warn: () => {} };
let status = 0, got = [];
class XMLHttpRequest { static DONE = 4; open() {} send() { this.readyState = 4; this.status = status; this.responseText = '{\"a\": 1}'; this.onreadystatechange(); } }
$fn
get('https://x/y?z', j => got.push(j.a));
const off = root.offline;
status = 200;
get('https://x/y?z', j => got.push(j.a));
process.stdout.write(\`\${off} \${root.offline} \${got.join(',')}\`);")
[[ $seq == "true false 1" ]] || fail "offline then answered: $seq (want: true false 1)"
echo "ok widgets-weather-offline"
