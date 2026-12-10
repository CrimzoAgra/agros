#!/usr/bin/env bash
# What Settings says: AgrOS's notes on Caelestia's options shown under their rows (the manual says they are), and none
# pointing at a separate Caelestia Settings app (there's one Settings)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
row=$here/.local/share/caelestia-overlay/AgrosRow.qml
grep -q 'text: root.setting?.note ?? ""' "$row" || fail "AgrosRow.qml doesn't show a setting's note"
python3 -I - "$here/.local/share/dots-settings/schema.json" <<'P' || fail "a note in the schema is out of date"
import json, sys
notes = {k: v["note"] for k, v in json.load(open(sys.argv[1], encoding="utf-8"))["caelestia-managed"].items() if "note" in v}
assert notes, "no notes"
for k, n in notes.items():
    assert "not this app" not in n and "own Settings app" not in n, f"{k}: {n}"
P
echo "ok settings-wording"
