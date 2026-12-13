#!/usr/bin/env bash
# An Epic Flatpak game (umu: GAMEID umu-<namespace>, so SteamGameId=<namespace> and the class steam_app_<namespace>,
# tagged game by user/apps.lua) is a game to game-focus too: its sound muted while you're elsewhere, like a Steam game's
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
on_exit 'kill "$(cat "$t/game")"'
# (the game: its own .exe under ~/Games, as the Epic Flatpak installs it, not Steam's games folder)
SteamGameId=e5e30c728f1947759251eb5283ffa6e3 bash -c 'exec -a "Z:\home\u\Games\BatmanArkhamKnight\Binaries\Win64\BatmanAK.exe" sleep 60' &
echo $! >"$t/game"
python3 -I - "$here/.local/bin/game-focus" "$(cat "$t/game")" <<'P'
import importlib.machinery, importlib.util, json, sys
path, pid = sys.argv[1], int(sys.argv[2])
loader = importlib.machinery.SourceFileLoader("gf", path)
gf = importlib.util.module_from_spec(importlib.util.spec_from_loader("gf", loader))
loader.exec_module(gf)
gf.setting = lambda k: k == "games.audio_focus"
clients = [{"address": "0x1", "pid": pid, "class": "steam_app_e5e30c728f1947759251eb5283ffa6e3",
            "workspace": {"id": 1}, "tags": ["game"]},
           {"address": "0x2", "pid": 1, "class": "librewolf", "workspace": {"id": 2}, "tags": []}]
gf.hypr = lambda *a: json.dumps(clients if a[0] == "clients" else clients[1])  # the browser focused
streams = [{"index": 0, "client": 0, "mute": False, "properties": {"application.process.id": str(pid)}}]
gf.pactl = lambda kind: json.dumps(streams if kind == "sink-inputs" else [])
muted = []
gf.subprocess.run = lambda cmd, **kw: muted.append(int(cmd[2])) if cmd[:2] == ["pactl", "set-sink-input-mute"] and cmd[3] == "1" else None
assert gf.is_game(clients[0]), "not a game to --game-open"
gf._update()
if 0 not in muted:
    sys.exit(f"FAIL: the Epic game's sound not muted while you're elsewhere (game_id: {gf.game_id(clients[0])!r})")
P
echo "ok game-focus-epic"
