#!/usr/bin/env bash
# What Settings says: AgrOS's notes on Caelestia's options shown under their rows (the manual says they are), and none
# pointing at a separate Caelestia Settings app (there's one Settings); Caelestia's workspace group shortcuts named by
# what they do on AgrOS (screen N with two or more screens)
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
mkdir -p "$t/.config/hypr" "$t/.config/caelestia"
cp "$here/.config/caelestia/hypr-vars.lua" "$t/.config/caelestia/"
cat >"$t/.config/hypr/variables.lua" <<'L'
    ---- KEYBINDS ----
    kbGoToWs                   = "SUPER",
    kbGoToWsGroup              = "CTRL + SUPER",
    kbMoveWinToWsGroup         = "CTRL + SUPER + ALT",
    -- All the following binds can be either an array of binds to bind multiple keys, or a single string.
    -- Workspaces
    kbNextWs                   = { "SUPER + mouse_down" },
    kbNextWsGroup              = "CTRL + SUPER + mouse_down",
    kbPrevWsGroup              = "CTRL + SUPER + mouse_up",
    -- Misc
    kbLauncher                 = "SUPER + SUPER_L",
    kbSession                  = "CTRL + ALT + Delete",
L
python3 -I - "$here" "$t" <<'P' || fail "Caelestia's shortcuts misnamed"
import importlib.machinery, importlib.util, sys
here, t = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("ds", f"{here}/.local/bin/dots-settings")
ds = importlib.util.module_from_spec(importlib.util.spec_from_loader("ds", loader))
loader.exec_module(ds)
ds.HOME = t
got = {s["key"].split(".", 1)[1]: s["label"] for g in ds._caelestia_keys() for s in g["settings"]}
want = {"kbGoToWs": "Go to workspace", "kbGoToWsGroup": "Go to screen N", "kbMoveWinToWsGroup": "Move window to screen N",
        "kbNextWs": "Next workspace", "kbNextWsGroup": "Next screen", "kbPrevWsGroup": "Previous screen",
        "kbLauncher": "App menu", "kbSession": "Power menu"}
for k, w in want.items():
    assert got.get(k, "").startswith(w), (k, got.get(k))
P
echo "ok settings-wording"
