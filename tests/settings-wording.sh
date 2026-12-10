#!/usr/bin/env bash
# What Settings says: AgrOS's notes on Caelestia's options shown under their rows (the manual says they are), and none
# pointing at a separate Caelestia Settings app (there's one Settings); Caelestia's workspace group shortcuts named by
# what they do on AgrOS (screen N with two or more screens); one name per thing: the app menu, the power menu, quick
# settings, in Settings' labels, the overlay's changes' names and the manual; AgrOS's own notifications sent as
# AgrOS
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
python3 -I - "$here" <<'P' || fail "an old name in what Settings shows"
import json, re, sys
here = sys.argv[1]
schema = json.load(open(f"{here}/.local/share/dots-settings/schema.json", encoding="utf-8"))
texts = [p["title"] for p in schema["pages"]] + [g.get("title", "") for p in schema["pages"] for g in p["groups"]]
texts += [s.get(k, "") for p in schema["pages"] for g in p["groups"] for s in g.get("settings", []) for k in ("label", "description")]
texts += [v.get("note", "") for v in schema["caelestia-managed"].values()]
# (every change's name, not only those with a switch (--list): the four windows' ones are said in its warnings)
code = open(f"{here}/.local/share/caelestia-overlay/patch.py", encoding="utf-8").read()
g = {"__file__": "patch.py"}
exec(compile(code[:code.index('if sys.argv[1:] == ["--list"]')], "patch.py", "exec"), g)
texts += [name for name, _ in g["FEATURES"]]
old = re.compile(r"super menu|session menu|utilities panel|\blauncher\b(?! entr)|lock and session", re.I)
bad = [t for t in texts if old.search(t) and "store launcher" not in t.lower()]
assert not bad, bad
P
# (Steam's "restart Steam" goes out as Steam on purpose, its sender picked in a variable: update-kinds' sender)
bad=$(grep -nE -- '-a "?(Dotfiles|Hyprland|Hyprbars|Caelestia|Updates|AppImage|Steam)\b|"-a", "(AppImage|Steam)"' \
    "$here"/.local/bin/* "$here"/packages/agros-system/auto-update || true)
[[ -z $bad ]] || fail "AgrOS's notifications not sent as AgrOS: $bad"
# The manual's map of Settings: pages as they are (no "Lock and session" page, no separate Caelestia Settings app, Lutris
# not preset at login), one name each, paths written with →
bad=$(grep -nE '\*\*Settings >|\*\*[A-Z][a-z]+ > [A-Z]|Lock and session|Caelestia.s (own )?Settings app|[Ss]uper menu|[Ss]ession menu|utilities panel|Lutris starts in the tray' "$here"/manual/*.md || true)
[[ -z $bad ]] || fail "the manual names Settings' old places or old names: $bad"
echo "ok settings-wording"
