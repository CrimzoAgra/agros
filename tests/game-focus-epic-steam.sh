#!/usr/bin/env bash
# game-focus: closing a game closes "Steam if it was only in its tray" 15 s later: the Steam that started that game.
# An Epic Flatpak game (umu: the class steam_app_<its Epic namespace>) counted as a Steam game ("steam": its window's
# class has a game id), so closing it shut down a Steam that sat in its tray for its own sake (friends, downloads),
# which had nothing to do with that game
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
on_exit 'kill "$(cat "$t/game")"'
SteamGameId=e5e30c728f1947759251eb5283ffa6e3 WINEPREFIX=$t/pfx bash -c \
    'exec -a "Z:\home\u\Games\BatmanArkhamKnight\Binaries\Win64\BatmanAK.exe" sleep 60' &
echo $! >"$t/game"
python3 -I - "$here/.local/bin/game-focus" "$(cat "$t/game")" <<'P'
import importlib.machinery, importlib.util, sys
path, pid = sys.argv[1], int(sys.argv[2])
loader = importlib.machinery.SourceFileLoader("gf", path)
gf = importlib.util.module_from_spec(importlib.util.spec_from_loader("gf", loader))
loader.exec_module(gf)
client = {"address": "0x1", "pid": pid, "class": "steam_app_e5e30c728f1947759251eb5283ffa6e3", "workspace": {"id": 1},
          "tags": ["game"]}
gf.remember_games([client])
game = gf.games_open.get("0x1")
if not game:
    print("FAIL: the Epic game not taken for a game at all"); sys.exit(1)
if game["steam"]:
    print("FAIL: an Epic Flatpak game counted as Steam's: closing it shuts down a Steam that was in its tray"); sys.exit(1)
P
echo "ok game-focus-epic-steam"
