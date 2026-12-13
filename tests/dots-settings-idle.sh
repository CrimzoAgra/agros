#!/usr/bin/env bash
# Settings' screen-off and sleep rows (Lock and session > Idle and sleep): read from Caelestia's list of idle entries
# (its JSON field, which was the only way to change them) and written back into it, the other entries and fields kept;
# Never turns that entry off; one missing made as AgrOS ships them; the battery rows only where there's a battery, and
# their entries those that wait while charging; seconds only; not in settings.json or settings.lua
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v jq >/dev/null || { skipped "no jq (json-edit's)"; echo "ok dots-settings-idle"; exit 0; }
mkdir -p "$t/caelestia" "$t/skel" "$t/power"
cp "$here/.config/caelestia/shell.json" "$t/skel/shell.json"
cp "$here/.config/caelestia/shell.json" "$t/caelestia/shell.json"
python3 -I - "$here" "$t" <<'P'
import contextlib, importlib.machinery, importlib.util, io, json, os, sys
here, t = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("ds", f"{here}/.local/bin/dots-settings")
ds = importlib.util.module_from_spec(importlib.util.spec_from_loader("ds", loader))
loader.exec_module(ds)
ds.SCHEMA, ds.CONFIG, ds.SETTINGS = f"{here}/.local/share/dots-settings/schema.json", f"{t}/dots", f"{t}/dots/settings.json"
ds.CAELESTIA_DIR, ds.SHIPPED_DIR, ds.HERE = f"{t}/caelestia", f"{t}/skel", f"{here}/.local/bin"
ds.AUTOSTART, ds.PATCHES, ds.POWER = [], {}, f"{t}/power"
# Caelestia's options as its plugin gives them: the idle list (its own default: lock, screen off, sleep), one other
CAELESTIA_DEFAULT = [{"timeout": 180, "idleAction": "lock"},
                     {"timeout": 300, "idleAction": "dpms off", "returnAction": "dpms on"},
                     {"timeout": 600, "idleAction": ["systemctl", "suspend-then-hibernate"]}]
ds.caelestia_options = lambda: {"caelestia-shell": [
    {"key": "general.idle.timeouts", "type": "QVariantList", "default": CAELESTIA_DEFAULT},
    {"key": "general.idle.lockBeforeSleep", "type": "bool", "default": True}], "caelestia-tokens": []}
ds.caelestia_vars = lambda: {}
ds.hyprctl = lambda *a: []


def run(*args):
    ds._files.clear()
    out = io.StringIO()
    try:
        with contextlib.redirect_stdout(out):
            ds.main(list(args))
    except SystemExit as e:
        return f"error: {e.code}"
    return out.getvalue()


def timeouts():
    return json.load(open(f"{t}/caelestia/shell.json"))["general"]["idle"]["timeouts"]


def rows():
    ds._files.clear()
    return {k: s for k, s in ds.all_settings(ds.schema(lists=False)).items() if k.startswith("idle.")}


# No battery: the three rows, AgrOS's times read from its list (screen off 10 minutes, sleep 30, power off never)
assert set(rows()) == {"idle.screen", "idle.sleep", "idle.poweroff"}, rows().keys()
assert json.loads(run("get", "idle.poweroff")) == ""
assert json.loads(run("get", "idle.screen")) == "600" and json.loads(run("get", "idle.sleep")) == "1800"
# A battery: its rows too, read from the entries that wait while charging (5 and 15 minutes)
open(f"{t}/power/BAT0", "w").close()
assert set(rows()) == {"idle.screen", "idle.sleep", "idle.poweroff", "idle.screen_battery", "idle.sleep_battery"}, rows().keys()
assert json.loads(run("get", "idle.screen_battery")) == "300" and json.loads(run("get", "idle.sleep_battery")) == "900"
# Changed: that entry's timeout, nothing else in the list
before = timeouts()
assert not run("set", "idle.sleep_battery", '"1200"', "--later"), "not applied as Caelestia's are (it watches its file)"
after = timeouts()
assert after[3]["timeout"] == 1200 and after[3]["idleAction"] == ["systemctl", "suspend"], after[3]
assert after[:3] == before[:3] and {**after[3], "timeout": 900} == before[3], after
assert json.loads(run("get", "idle.sleep_battery")) == "1200" and json.loads(run("get", "idle.sleep")) == "1800"
# Never: turned off (kept, to come back with its fields), read as Never; a time again turns it on
run("set", "idle.screen", '""')
assert timeouts()[0]["enabled"] is False and timeouts()[0]["timeout"] == 600, timeouts()[0]
assert json.loads(run("get", "idle.screen")) == "" and json.loads(run("get", "idle.screen_battery")) == "300"
run("set", "idle.screen", '"900"')
assert timeouts()[0]["enabled"] is True and timeouts()[0]["timeout"] == 900, timeouts()[0]
# Not a number of seconds: refused, nothing written
for bad in ('"5 min"', '"-60"', '"0"', '"1e3"'):
    assert run("set", "idle.screen", bad).startswith("error"), f"{bad} taken"
assert timeouts()[0]["timeout"] == 900
# Kept only in Caelestia's file: not in settings.json nor settings.lua
assert not os.path.exists(ds.SETTINGS) or not any(k.startswith("idle.") for k in json.load(open(ds.SETTINGS)))
run("set", "caelestia-shell.general.idle.lockBeforeSleep", "false")
run("lua")
assert "idle." not in open(f"{t}/dots/settings.lua").read(), "the idle rows written to settings.lua"
# No list in your file (Caelestia's default then: lock, screen off at 5, suspend-then-hibernate at 10): read from it;
# a battery row with no entry of its own made as AgrOS ships them, the others kept
shell = json.load(open(f"{t}/caelestia/shell.json"))
del shell["general"]["idle"]["timeouts"]
json.dump(shell, open(f"{t}/caelestia/shell.json", "w"))
assert json.loads(run("get", "idle.screen")) == "300" and json.loads(run("get", "idle.sleep")) == "600"
assert json.loads(run("get", "idle.screen_battery")) == ""
run("set", "idle.screen_battery", '"120"')
got = timeouts()
assert got[:3] == CAELESTIA_DEFAULT, got
assert got[3] == {"enabled": True, "idleAction": "dpms off", "inhibitWhenAudio": False, "inhibitWhenCharging": True,
                  "respectInhibitors": True, "returnAction": "dpms on", "timeout": 120}, got[3]
# Power off after: an entry of its own (systemctl poweroff, not under sound playing), then read back
run("set", "idle.poweroff", '"3600"')
assert {"enabled": True, "idleAction": ["systemctl", "poweroff"], "inhibitWhenAudio": True, "inhibitWhenCharging": False,
        "respectInhibitors": True, "timeout": 3600} in timeouts(), timeouts()
assert json.loads(run("get", "idle.poweroff")) == "3600" and json.loads(run("get", "idle.sleep")) == "600"
run("set", "idle.poweroff", '""')
assert json.loads(run("get", "idle.poweroff")) == ""
# On a page of their own, Power and sleep; the JSON field not on it (in All Caelestia options only)
pages = ds.schema(lists=False)["pages"]
power = next(p for p in pages if p["id"] == "power")
assert {"idle.screen", "idle.sleep", "idle.poweroff"} <= {s["key"] for g in power["groups"] for s in g["settings"]}
assert not any(s["key"].startswith("idle.") for p in pages if p["id"] != "power" for g in p["groups"] for s in g["settings"])
assert not any(s["key"] == ds.IDLE_KEY for g in power["groups"] for s in g["settings"]), "the JSON field still there"
# Not live ("values", scripts'): no idle rows (nothing to read them from), no crash
assert not any(k.startswith("idle.") for k in ds.all_settings(ds.schema(live=False))), "idle rows with no Caelestia"
P
echo "ok dots-settings-idle"
