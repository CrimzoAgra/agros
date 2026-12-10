#!/usr/bin/env bash
# Settings' Features page: no switch that takes Settings' own working away (its AgrOS pages, this page among them, or
# its opening at a page), one an older Settings saved off still on; the overlays' long lists of changes start folded
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
patch=$here/.local/share/caelestia-overlay/patch.py
ids=$(python3 -I "$patch" --list | python3 -c 'import json, sys; print(*(f["id"] for f in json.load(sys.stdin)))')
for f in nexus_pages settings_open_at; do
    if grep -qw "$f" <<<"$ids"; then fail "the Features page has a switch for $f: off, Settings loses its own pages"; fi
done
grep -qw nexus_snappy <<<"$ids" || fail "Settings' quicker pages lost their switch: $ids"
# Saved off by an older Settings (its switch gone now, so it couldn't be turned on again): on all the same
stub dots-settings 'echo "{\"caelestia.nexus_pages\": false, \"caelestia.settings_open_at\": false, \"caelestia.dock\": false}"'
off=$(DOTS_SETTINGS=$t/bin/dots-settings python3 -I - "$patch" <<'P'
import sys
code = open(sys.argv[1], encoding="utf-8").read()
g = {"__file__": sys.argv[1]}
exec(compile(code[:code.index('if sys.argv[1:] == ["--list"]')], sys.argv[1], "exec"), g)
print(*sorted(g["turned_off"]()))
P
)
[[ $off == dock ]] || fail "turned off by an older Settings' choice: $off (only the dock's should be)"
# The Features page's groups of the overlays' changes (~75 Caelestia's, Lutris's) folded, as Advanced's are
python3 -I - "$here/.local/share/dots-settings/schema.json" <<'P' || fail "the Features page's change lists aren't folded"
import json, sys
page = next(p for p in json.load(open(sys.argv[1], encoding="utf-8"))["pages"] if p["id"] == "features")
froms = {g["from"]: g.get("folded") for g in page["groups"] if "from" in g}
assert froms == {"lutris": True, "caelestia": True}, froms
P
grep -q 'folded: g.folded === true' "$here/.local/share/caelestia-overlay/AgrosSections.qml" &&
    grep -q 'property bool folds: root.groups.find(g => g.title === modelData)?.folded ||' \
        "$here/.local/share/caelestia-overlay/AgrosSections.qml" || fail "AgrosSections.qml ignores a group's \"folded\""
echo "ok settings-features"
