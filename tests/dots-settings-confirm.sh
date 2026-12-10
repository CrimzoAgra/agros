#!/usr/bin/env bash
# A screen's new mode, scale or orientation (Settings' Display page) put back by itself unless kept: the old value kept
# as it changes (the first one's, changed twice), its time started as it applies (not with a game open, the reload
# waiting), its timer a process of its own that puts that change back (an earlier timer not a later change's), said in
# a notification; Keep ends it, Revert puts it back now; one left from a session that ended put back at the next login
# (migrate), not one whose time still runs; the position and other settings not asked about. There was no way back
# from a mode the screen couldn't show
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/stubs" "$t/dots"
# (dots-settings' other scripts beside it, these three stand-ins in their place)
ln -s "$here"/.local/bin/* "$t/stubs/"
rm "$t/stubs/game-focus" "$t/stubs/notify-when-up" "$t/stubs/dots-settings"
printf '#!/bin/sh\nexit "$(cat %s/game 2>/dev/null || echo 1)"\n' "$t" >"$t/stubs/game-focus"
printf '#!/bin/sh\necho "$*" >>%s/notified\n' "$t" >"$t/stubs/notify-when-up"
printf '#!/bin/sh\necho "$*" >%s/timer-ran\n' "$t" >"$t/stubs/dots-settings"
chmod +x "$t/stubs/"*
python3 -I - "$here" "$t" <<'P'
import contextlib, importlib.machinery, importlib.util, io, json, os, subprocess, sys, time
here, t = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("ds", f"{here}/.local/bin/dots-settings")
ds = importlib.util.module_from_spec(importlib.util.spec_from_loader("ds", loader))
loader.exec_module(ds)
ds.SCHEMA, ds.CONFIG, ds.SETTINGS = f"{here}/.local/share/dots-settings/schema.json", f"{t}/dots", f"{t}/dots/settings.json"
ds.CAELESTIA_DIR, ds.SHIPPED_DIR, ds.HERE = f"{t}/caelestia", f"{t}/skel", f"{t}/stubs"
ds.AUTOSTART, ds.PATCHES = [f"{t}/xdg-autostart", f"{t}/autostart"], {}
ds.CONFIRM = f"{t}/state/screen-confirm.json"
ds.APPLY = {**ds.APPLY, "hypr": ["true"]}
ds.caelestia_options = lambda: {}
ds.caelestia_vars = lambda: {}
ds.hyprctl = lambda *a: [{"description": "Some Screen 1", "name": "DP-1", "make": "M", "model": "S", "width": 1920,
                          "height": 1080, "refreshRate": 60.0, "scale": 1.0,
                          "availableModes": ["1920x1080@60.00Hz", "1280x720@60.00Hz"]}] if a[0] == "monitors" else []
timers = []
ds.start_timer = timers.append
mode, scale, pos = "screens.Some Screen 1.mode", "screens.Some Screen 1.scale", "screens.Some Screen 1.position"


def run(*args):
    out = io.StringIO()
    try:
        with contextlib.redirect_stdout(out):
            ds.main(list(args))
    except SystemExit as e:
        return f"error: {e.code}"
    return out.getvalue()


def saved():
    return json.load(open(ds.SETTINGS)) if os.path.exists(ds.SETTINGS) else {}


def pending():
    return json.load(open(ds.CONFIRM)) if os.path.exists(ds.CONFIRM) else None


# Changed (as the Settings app does: saved, applied a moment later): the old value kept, its time not running yet
assert run("set", mode, '"1280x720@60.00"', "--later") == "hypr\n"
c = pending()
assert c and c["keys"] == {mode: None} and c["deadline"] is None, c
# ...applied: its time runs, and the timer that puts it back, with this change's token
before = time.time()
assert run("apply", "hypr") == ""
c = pending()
assert before + 14 <= c["deadline"] <= time.time() + 15, c
assert len(timers) == 1 and timers[0][-3:] == ["15", os.path.realpath(f"{here}/.local/bin/dots-settings"), c["token"]], timers
# ...the timer's command: run after its seconds, it runs this with "revert <token>"
subprocess.run(timers[0][:4] + ["0", f"{t}/stubs/dots-settings", "abc123"], check=True)
assert open(f"{t}/timer-ran").read() == "revert abc123\n", "the timer doesn't run the revert"
# Changed again before it's kept: the first old value still the one to go back to, a new token (the old timer does nothing)
old_token = c["token"]
run("set", mode, '"1920x1080@60.00"', "--later")
run("apply", "hypr")
c = pending()
assert c["keys"] == {mode: None} and c["token"] != old_token and len(timers) == 2, c
assert run("revert", old_token) == "" and saved()[mode] == "1920x1080@60.00" and pending(), "an older change's timer put this one back"
# The timer: put back, applied, said
assert run("revert", c["token"]) == ""
assert mode not in saved() and pending() is None, (saved(), pending())
assert '["screens.Some Screen 1.mode"]' not in open(f"{t}/dots/settings.lua").read(), "settings.lua not written back"
for _ in range(50):  # (sent in the background: not waited for)
    if os.path.exists(f"{t}/notified"):
        break
    time.sleep(0.1)
assert "Display settings put back" in open(f"{t}/notified").read(), "not said"
os.remove(f"{t}/notified")
# Keep: the change stays, nothing to put back; Revert (the button): put back at once, nothing said
run("set", scale, '"1.5"', "--later"); run("apply", "hypr")
run("keep")
assert pending() is None and saved()[scale] == "1.5"
run("set", scale, '"1.25"', "--later"); run("apply", "hypr")
assert pending()["keys"] == {scale: "1.5"}
run("revert")
time.sleep(0.5)
assert saved()[scale] == "1.5" and pending() is None and not os.path.exists(f"{t}/notified")
# Orientation too; the same value again, the position and others: nothing asked
run("set", "screens.Some Screen 1.transform", '"1"', "--later")
assert pending()["keys"] == {"screens.Some Screen 1.transform": None}
run("keep")
run("set", scale, '"1.5"', "--later"); run("set", pos, '"1920x0"', "--later"); run("set", "input.repeat_rate", "40", "--later")
assert pending() is None, pending()
# A game open: the reload waits for it, so nothing to keep yet: not asked, nothing put back
open(f"{t}/game", "w").write("0")
run("set", mode, '"1280x720@60.00"', "--later")
n = len(timers)
assert run("apply", "hypr") == "deferred\n" and pending() is None and len(timers) == n
os.remove(f"{t}/game")
# Left from a session that ended in its time (or never applied): put back at the next login; one whose time still
# runs (an update's run of migrate meanwhile) left alone
run("set", mode, '"1920x1080@60.00"', "--later")
run("apply", "hypr")
run("migrate")
assert saved()[mode] == "1920x1080@60.00" and pending(), "put back while its time still ran"
c = pending(); c["deadline"] = time.time() - 1; json.dump(c, open(ds.CONFIRM, "w"))
run("migrate")
assert saved()[mode] == "1280x720@60.00" and pending() is None, "a change left unkept not put back at login"
P
echo "ok dots-settings-confirm"
