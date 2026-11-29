#!/usr/bin/env bash
# A hidden game held back (game-focus): a game none of whose windows shows (minimised to a special workspace, or on a
# workspace no screen shows) gets its Steam scope's CPUQuota set to half a core, lifted as a window shows again, as
# its windows go, and when the setting's off; a game shown on another screen, or not in a scope of its own, left alone
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
python3 -I - "$here/.local/bin/game-focus" <<'P'
import importlib.machinery, importlib.util, os, sys
path = sys.argv[1]
loader = importlib.machinery.SourceFileLoader("gf", path)
gf = importlib.util.module_from_spec(importlib.util.spec_from_loader("gf", loader))
loader.exec_module(gf)
# (this process's own scope, read from /proc: no Steam game's)
if gf.game_scope(os.getpid()) != "":
    sys.exit(f"FAIL: this process's scope taken for a Steam game's: {open('/proc/self/cgroup').read()}")
scopes = {10: "app-steam-app42-7.scope", 20: "app-steam-app43-8.scope", 30: ""}
gf.game_scope = lambda pid: scopes.get(pid, "")
calls = []
gf.subprocess.run = lambda cmd, **kw: calls.append(" ".join(cmd[4:]))
on = {"games.background_cpu": True}
gf.setting = lambda k: on.get(k, True)
def game(pid, ws, app):
    return {"address": f"0x{pid}", "pid": pid, "class": f"steam_app_{app}", "workspace": {"id": ws}, "tags": []}
mons = [{"activeWorkspace": {"id": 1}, "specialWorkspace": {"id": 0}}, {"activeWorkspace": {"id": 2}, "specialWorkspace": {"id": 0}}]
def run(clients, want, what):
    calls.clear()
    gf.hold_hidden(clients, mons)
    if calls != want:
        sys.exit(f"FAIL: {what}: {calls}")
# 42 minimised (special workspace -98), 43 shown on the second screen, a game with no scope of its own hidden
run([game(10, -98, 42), game(20, 2, 43), game(30, 5, 44)], ["app-steam-app42-7.scope CPUQuota=50%"],
    "only the hidden game in its own scope held")
run([game(10, -98, 42), game(20, 2, 43)], [], "a held game held again")
run([game(10, 1, 42), game(20, 2, 43)], ["app-steam-app42-7.scope CPUQuota="], "a game shown again not freed")
# 43's workspace no longer shown, then its window gone (still held: freed)
run([game(10, 1, 42), game(20, 3, 43)], ["app-steam-app43-8.scope CPUQuota=50%"], "a game on a workspace no screen shows not held")
run([game(10, 1, 42)], ["app-steam-app43-8.scope CPUQuota="], "a held game's windows gone, its scope not freed")
# A game with one window hidden and another shown: not held. The setting off: freed
run([game(10, 1, 42), {**game(10, -98, 42), "address": "0x99"}], [], "a game with a window showing held")
run([game(10, -98, 42)], ["app-steam-app42-7.scope CPUQuota=50%"], "held")
on["games.background_cpu"] = False
run([game(10, -98, 42)], ["app-steam-app42-7.scope CPUQuota="], "the setting off, a held game not freed")
P
echo "ok game-focus-background"
