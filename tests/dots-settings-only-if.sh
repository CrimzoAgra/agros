#!/usr/bin/env bash
# dots-settings: a setting with "only_if" is shown, set and read only while its command exits 0: hibernation's switch
# (session.hibernate) only on a PC with a battery (agros-hibernate battery, a stand-in here), never on a desktop PC; a
# Hyprland "lua" schema (not live, nothing asked of the PC) keeps it
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
stub agros-hibernate '[ "$1" = battery ] && exit "${BATTERY_RC:-0}"; [ "$1" = status ] && exit 1; exit 2'
PATH=$t/bin:$PATH python3 -I - "$here" "$t" <<'P' || fail "only_if not honoured"
import importlib.machinery, importlib.util, os, sys
here, t = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("ds", f"{here}/.local/bin/dots-settings")
ds = importlib.util.module_from_spec(importlib.util.spec_from_loader("ds", loader))
loader.exec_module(ds)
ds.CACHE, ds.CAELESTIA_DIR, ds.CAELESTIA_CONFIG = f"{t}/caelestia-options.json", f"{t}/caelestia", f"{t}/no-caelestia"
ds.SCHEMA, ds.CONFIG, ds.SETTINGS = f"{here}/.local/share/dots-settings/schema.json", t, f"{t}/settings.json"
ds.PATCHES = {"caelestia": f"{here}/.local/share/caelestia-overlay/patch.py", "lutris": f"{here}/.local/share/lutris-overlay/patch.py"}
def keys(**kw):
    return {s["key"] for p in ds.schema(**kw)["pages"] for g in p["groups"] for s in g.get("settings", [])}
os.environ["BATTERY_RC"] = "0"
assert "session.hibernate" in keys(lists=False), "a laptop: hibernation's switch not shown"
os.environ["BATTERY_RC"] = "1"
assert "session.hibernate" not in keys(lists=False), "a desktop PC: hibernation's switch shown"
assert "windows.mode" in keys(lists=False), "a setting without only_if dropped"
assert "session.hibernate" in keys(live=False), "the lua schema dropped a setting only_if is for"
P
echo "ok dots-settings-only-if"
