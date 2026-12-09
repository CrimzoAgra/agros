#!/usr/bin/env bash
# The switches scripts read straight from settings.json as "on unless it says off" (game-focus, game-hdr, amoled-apps,
# the Look page's mode line) default to on in the Settings app's schema too: one turned off by default there, and those
# scripts would quietly run it while the app showed it off
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
python3 -I - "$here/.local/share/dots-settings/schema.json" <<'P' || fail "a switch read as on unless off isn't on by default in schema.json"
import json, sys
found = {}
def walk(o):
    if isinstance(o, dict):
        k = o.get("key")
        if isinstance(k, str) and (k.startswith("games.") or k == "look.amoled") and o.get("type") == "bool":
            found[k] = o.get("default")
        for v in o.values():
            walk(v)
    elif isinstance(o, list):
        for v in o:
            walk(v)
walk(json.load(open(sys.argv[1])))
assert "look.amoled" in found and "games.hdr" in found, f"keys not found: {sorted(found)}"
# (the ones read the other way, off unless it says on: off by default, as the scripts read them)
off_unless_on = {"games.mangohud"}
off = [k for k, d in found.items() if d is not (k not in off_unless_on)]
assert not off, f"not on by default: {off}"
P
echo "ok settings-on-defaults"
