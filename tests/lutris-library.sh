#!/usr/bin/env bash
# lutris-library and Battle.net: signed out, none of Lutris's built-in list of every Blizzard game joins the library
# (and an older run's are taken out); signed in, the account's games join, ones gone from it leave; installed ones stay.
# The store launchers: listed under Launchers (installed or not, one entry each), unhidden; Steam's installed, opening
# the system's Steam, else Flathub's
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
export HOME=$t XDG_DATA_HOME=$t/.local/share XDG_CACHE_HOME=$t/.cache XDG_CONFIG_HOME=$t/.config
# Steam installed on the system: a stand-in first on the PATH (its Launchers entry opens it, no install); no Flathub's
# (a stand-in flatpak without it: this machine's own may have it)
mkdir -p "$t/bin" && printf '#!/bin/sh\n' >"$t/bin/steam" && printf '#!/bin/sh\nexit 1\n' >"$t/bin/flatpak" &&
    chmod +x "$t/bin/steam" "$t/bin/flatpak" && export PATH="$t/bin:$PATH"
mkdir -p "$t/.local/share/lutris" "$t/.cache/lutris" "$t/.config/lutris"
python3 -I - <<'P'
import gi
gi.require_version("Gtk", "3.0"); gi.require_version("Gdk", "3.0")
from lutris.database.schema import syncdb
from lutris import settings
import sqlite3
syncdb()
db = sqlite3.connect(settings.DB_PATH)
with db:
    db.executemany("INSERT INTO service_games (service, appid, name, slug) VALUES ('battlenet', ?, ?, ?)",
                   [("s2", "StarCraft II", "starcraft-ii"), ("d3", "Diablo III", "diablo-iii")])
    db.execute("INSERT INTO games (name, slug, installed, service, service_id) VALUES ('Old', 'old', 0, 'battlenet', 'w1')")
    db.execute("INSERT INTO games (name, slug, runner, installed, service, service_id) VALUES ('Mine', 'mine', 'wine', 1, 'battlenet', 'hsb')")
    # A store launcher installed, and hidden by an older run
    db.execute("INSERT INTO games (name, slug, runner, installed) VALUES ('EA App', 'ea-app', 'wine', 1)")
    db.execute("INSERT INTO categories (name) VALUES ('.hidden')")
    db.execute("INSERT INTO games_categories (game_id, category_id) SELECT g.id, c.id FROM games g, categories c WHERE g.slug = 'ea-app' AND c.name = '.hidden'")
    # A catalogue source (Flathub): not games you own
    db.execute("INSERT INTO service_games (service, appid, name, slug) VALUES ('flathub', 'org.x.App', 'App', 'app')")
P
q() { python3 -Ic 'import sqlite3, sys; print(",".join(sorted(r[0] for r in sqlite3.connect(sys.argv[1]).execute("SELECT service_id FROM games WHERE service = '"'battlenet'"'"))))' "$t/.local/share/lutris/pga.db"; }
run() { python3 -I "$here/.local/bin/lutris-library" >/dev/null 2>&1 || { echo "FAIL: lutris-library failed"; python3 -I "$here/.local/bin/lutris-library"; exit 1; }; }
run
[[ $(q) == hsb ]] || { echo "FAIL: signed out, Battle.net games are $(q) (want only the installed hsb)"; exit 1; }
python3 -I - "$t/.local/share/lutris/pga.db" <<'P' || { echo "FAIL: the store launchers aren't listed under Launchers as they should be"; exit 1; }
import sqlite3, sys
db = sqlite3.connect(sys.argv[1])
by_category = lambda name: sorted(s for (s,) in db.execute("SELECT g.slug FROM games g JOIN games_categories gc ON gc.game_id = g.id JOIN categories c ON c.id = gc.category_id WHERE c.name = ?", (name,)))
assert by_category("Launchers") == ["battlenet", "ea-app", "gog-galaxy", "rockstar-games-launcher", "steam", "ubisoft-connect"], by_category("Launchers")
assert by_category(".hidden") == [], by_category(".hidden")
assert db.execute("SELECT count(*) FROM games WHERE slug = 'ea-app' AND installed = 1").fetchone() == (1,)
assert db.execute("SELECT count(*) FROM games WHERE slug = 'gog-galaxy' AND installed = 0 AND service IS NULL").fetchone() == (1,)
P
echo "[]" >"$t/.cache/lutris/bnet-owned.json"
run
[[ $(q) == hsb ]] || { echo "FAIL: Lutris without the sign-in patch, Battle.net games are $(q) (want only hsb)"; exit 1; }
mkdir -p "$t/.cache/lutris-overlay/lutris/services"; echo '# lutris-owned' >"$t/.cache/lutris-overlay/lutris/services/battlenet.py"
run
[[ $(q) == d3,hsb,s2 ]] || { echo "FAIL: signed in, Battle.net games are $(q) (want d3,hsb,s2)"; exit 1; }
python3 -Ic 'import sqlite3, sys; sys.exit(sqlite3.connect(sys.argv[1]).execute("SELECT count(*) FROM games WHERE service = '"'flathub'"'").fetchone()[0])' "$t/.local/share/lutris/pga.db" ||
    { echo "FAIL: a Flathub catalogue entry was added to the library"; exit 1; }
# A failed rebuild: plain Lutris runs (every Blizzard game again), the old patched copy still there
touch "$t/.cache/lutris-overlay.failed"
run
[[ $(q) == hsb ]] || { echo "FAIL: after a failed Lutris rebuild, Battle.net games are $(q) (want only hsb)"; exit 1; }
rm "$t/.cache/lutris-overlay.failed"
run
python3 -Ic 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("DELETE FROM service_games WHERE appid = '"'d3'"'"); c.commit()' "$t/.local/share/lutris/pga.db"
run
[[ $(q) == hsb,s2 ]] || { echo "FAIL: a game gone from the account stayed: $(q)"; exit 1; }
# A reload under way (Lutris emptied its Battle.net list to refill it): nothing taken out
python3 -Ic 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("DELETE FROM service_games WHERE service = '"'battlenet'"'"); c.commit()' "$t/.local/share/lutris/pga.db"
run
[[ $(q) == hsb,s2 ]] || { echo "FAIL: games taken out while the Battle.net list was being reloaded: $(q)"; exit 1; }
# Lutris never run (agros-welcome on a fresh install): its folders and database made, the launchers listed for its first window
rm -rf "$t/.local/share/lutris" "$t/.cache/lutris" "$t/.config/lutris"
run
# (with no ~/.config/lutris, Lutris keeps its configs in its data folder)
[[ -f $t/.local/share/lutris/pga.db && -d $t/.local/share/lutris/coverart && -d $t/.local/share/lutris/games && -d $t/.cache/lutris/installer ]] ||
    { echo "FAIL: Lutris's folders and database weren't made"; ls -R "$t/.local/share" "$t/.cache"; exit 1; }
python3 -I - "$t/.local/share/lutris/pga.db" <<'P' || { echo "FAIL: in a database made by the script the launchers aren't listed"; exit 1; }
import sqlite3, sys
db = sqlite3.connect(sys.argv[1])
assert db.execute("SELECT count(*) FROM games g JOIN games_categories gc ON gc.game_id = g.id JOIN categories c ON c.id = gc.category_id WHERE c.name = 'Launchers'").fetchone() == (6,)
assert db.execute("SELECT count(*) FROM games WHERE installed = 0 AND runner IS NULL").fetchone() == (5,)
# Steam: installed, opening the system's
import os
((runner, config),) = db.execute("SELECT runner, configpath FROM games WHERE slug = 'steam' AND installed = 1").fetchall()
assert runner == "linux", runner
assert "/bin/steam" in open(os.path.expanduser(f"~/.local/share/lutris/games/{config}.yml")).read()
P
# The covers bundled in /etc/skel (lutris.net has none for them): copied in when missing, one you have kept
mkdir -p "$t/skel/.local/share/lutris/coverart"; echo bundled >"$t/skel/.local/share/lutris/coverart/bundled-only.png"
echo bundled >"$t/skel/.local/share/lutris/coverart/mine.jpg"; echo yours >"$t/.local/share/lutris/coverart/mine.png"
AGROS_SKEL=$t/skel run
[[ $(cat "$t/.local/share/lutris/coverart/bundled-only.png" 2>/dev/null) == bundled ]] || { echo "FAIL: a bundled cover not copied in"; exit 1; }
[[ ! -e $t/.local/share/lutris/coverart/mine.jpg && $(cat "$t/.local/share/lutris/coverart/mine.png") == yours ]] ||
    { echo "FAIL: a bundled cover taken over one you have"; exit 1; }
# Flathub's Steam (a stand-in flatpak with it, no steam on the PATH; with the system's too, the same): its entry
# installed too, opening it with flatpak; the one made for the system's before, Flathub's installed since, opening
# Flathub's now (the system's set itself up again, empty), the rest of its settings kept
mkdir -p "$t/flat" && ln -s "$(command -v python3)" "$t/flat/python3"
printf '#!/bin/sh\n[ "$*" = "info com.valvesoftware.Steam" ]\n' >"$t/flat/flatpak" && chmod +x "$t/flat/flatpak"
steamyml=$(python3 -Ic 'import sqlite3, sys; print(sqlite3.connect(sys.argv[1]).execute("SELECT configpath FROM games WHERE slug = '"'steam'"'").fetchone()[0])' "$t/.local/share/lutris/pga.db")
steamyml=$t/.local/share/lutris/games/$steamyml.yml
printf 'system:\n  env:\n    MINE: "1"\n' >>"$steamyml"
PATH=$t/flat:$PATH run
python3 -I - "$steamyml" "$t/flat/flatpak" <<'P' || { echo "FAIL: the entry made for the system's Steam doesn't open Flathub's installed since: $(cat "$steamyml")"; exit 1; }
import sys, yaml
config = yaml.safe_load(open(sys.argv[1]))
assert config == {"game": {"exe": sys.argv[2], "args": "run com.valvesoftware.Steam"}, "system": {"env": {"MINE": "1"}}}, config
P
rm -rf "$t/.local/share/lutris" "$t/.cache/lutris" "$t/.config/lutris"
PATH=$t/flat run
python3 -I - "$t/.local/share/lutris/pga.db" "$t/flat/flatpak" <<'P' || { echo "FAIL: with only Flathub's Steam its entry isn't installed opening it"; exit 1; }
import os, sqlite3, sys, yaml
((config,),) = sqlite3.connect(sys.argv[1]).execute("SELECT configpath FROM games WHERE slug = 'steam' AND installed = 1 AND runner = 'linux'").fetchall()
game = yaml.safe_load(open(os.path.expanduser(f"~/.local/share/lutris/games/{config}.yml")))["game"]
assert game == {"exe": sys.argv[2], "args": "run com.valvesoftware.Steam"}, game
P
# Flathub's Steam where newer versions of it keep it (~/.var/app/<id>/.local/share/Steam, no data/Steam): its installed
# game joins the library (in Lutris's Steam list already: no cover download)
lib=$t/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps
mkdir -p "$lib/common/Game"
printf '"AppState"
{
	"appid"		"42"
	"name"		"Flat Game"
	"StateFlags"		"4"
	"installdir"		"Game"
}
' >"$lib/appmanifest_42.acf"
python3 -Ic 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("INSERT INTO service_games (service, appid, name, slug) VALUES ('"'steam', '42', 'Flat Game', 'flat-game'"')"); c.commit()' "$t/.local/share/lutris/pga.db"
PATH=$t/flat run
python3 -Ic 'import sqlite3, sys; sys.exit(sqlite3.connect(sys.argv[1]).execute("SELECT count(*) FROM games WHERE service = '"'steam'"' AND service_id = '"'42'"' AND installed = 1").fetchone()[0] != 1)' "$t/.local/share/lutris/pga.db" ||
    { echo "FAIL: Flathub's Steam's installed game didn't join the library"; exit 1; }
# Marked uninstalled by a sync while its drive wasn't mounted (Lutris's entry kept): installed again once it's back
python3 -Ic 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("UPDATE games SET installed = 0, installer_slug = '"'steam-42'"' WHERE service_id = '"'42'"'"); c.commit()' "$t/.local/share/lutris/pga.db"
PATH=$t/flat run
python3 -Ic 'import sqlite3, sys; sys.exit(sqlite3.connect(sys.argv[1]).execute("SELECT count(*) FROM games WHERE service = '"'steam'"' AND service_id = '"'42'"' AND installed = 1 AND runner = '"'steam'"'").fetchone()[0] != 1)' "$t/.local/share/lutris/pga.db" ||
    { echo "FAIL: a Steam game back from an unmounted drive is still not installed"; exit 1; }
# Epic: a game joins, its add-ons (a DLC, a map) don't, and an add-on added by an older run is hidden. Lutris's library
# sync's entries (your lutris.net account's, no store id): given their id back, not added again beside it; the one this
# script had added gives way; an add-on among them hidden
python3 -I - "$t/.local/share/lutris/pga.db" <<'P2'
import json, sqlite3, sys
c = sqlite3.connect(sys.argv[1])
c.executemany("INSERT INTO service_games (service, appid, name, slug, details) VALUES ('egs', ?, ?, ?, ?)", [
    ("game", "Epic Game", "epic-game", json.dumps({"categories": [{"path": "games"}]})),
    ("dlc", "Some DLC", "some-dlc", json.dumps({"mainGameItem": {"id": "x"}, "categories": [{"path": "dlc"}]})),
    ("map", "Berlin", "berlin", json.dumps({"categories": [{"path": "addons"}]})),
    ("synced", "Synced Game", "synced-game", json.dumps({"categories": [{"path": "games"}]})),
    ("route", "Dubai", "dubai", json.dumps({"categories": [{"path": "addons"}]})),
    # (named apart by Epic and by Lutris's slug of its name, your other PC's: k-ln for Köln)
    ("koln", "Schnellfahrstrecke Köln-Aachen", "schnellfahrstrecke-koln-aachen",
     json.dumps({"categories": [{"path": "addons"}]}))])
c.execute("INSERT INTO games (name, slug, installed, service, service_id) VALUES ('Berlin', 'berlin', 0, 'egs', 'map')")
c.execute("INSERT INTO games (name, slug, installed, service, service_id) VALUES ('Synced Game', 'synced-game', 0, 'egs', 'synced')")
c.executemany("INSERT INTO games (name, slug, installed, service, playtime) VALUES (?, ?, 0, 'egs', ?)",
              [("Synced Game", "synced-game", 5.0), ("Dubai", "dubai", 0),
               ("Schnellfahrstrecke Köln-Aachen", "schnellfahrstrecke-k-ln-aachen", 0)])
c.commit()
P2
run
python3 -I - "$t/.local/share/lutris/pga.db" <<'P2' || { echo "FAIL: Epic's games and add-ons (synced ones too) not as they should be"; exit 1; }
import sqlite3, sys
c = sqlite3.connect(sys.argv[1])
hidden = {i for (i,) in c.execute("SELECT game_id FROM games_categories gc JOIN categories k ON k.id = gc.category_id "
                                   "WHERE k.name = '.hidden'")}
rows = {(sid, pt, gid in hidden) for gid, sid, pt in c.execute("SELECT id, service_id, playtime FROM games WHERE service = 'egs'")}
want = {("game", 0.0, False), ("map", 0.0, True), ("synced", 5.0, False), ("route", 0.0, True), ("koln", 0.0, True)}
assert {(s, p or 0.0, h) for s, p, h in rows} == want, rows
P2
# The app menu: an installed launcher (EA App here) and game (flat-game, Steam's, from above) get Lutris's entry; Steam none (its own steam.desktop stands for
# it), nor games not installed. One you delete isn't made again; one made here goes when its game is no longer installed
apps=$t/.local/share/applications
rm -rf "$apps" "$t/.local/state/lutris-library-menu"  # (the runs above, on a library since made again)
# (EA App a Wine game in its own prefix; flat-game's icon in its Steam's cache)
mkdir -p "$t/Games/ea-app"
python3 -I - "$t/.local/share/lutris/pga.db" "$t/Games/ea-app" <<'P'
import gi, sqlite3, sys
gi.require_version("Gtk", "3.0"); gi.require_version("Gdk", "3.0")
from lutris.config import write_game_config
config = write_game_config("ea-app", {"game": {"exe": "drive_c/EA/EALauncher.exe", "prefix": sys.argv[2]}})
c = sqlite3.connect(sys.argv[1])
c.execute("UPDATE games SET installed = 1, runner = 'wine', configpath = ? WHERE slug = 'ea-app'", (config,))
c.commit()
P
cache=${lib%/steamapps}/appcache/librarycache/42
mkdir -p "$cache" && python3 -Ic 'import gi; gi.require_version("GdkPixbuf", "2.0"); from gi.repository import GdkPixbuf; import sys; GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, False, 8, 32, 32).savev(sys.argv[1], "jpeg", [], [])' "$cache/$(printf 'b%.0s' {1..40}).jpg"
mkdir -p "$apps" && printf '[Desktop Entry]\nType=Application\nName=Steam\nExec=steam\n' >"$apps/steam.desktop"
run
menu() { (cd "$apps" && ls net.lutris.* 2>/dev/null | sed 's/-[0-9]*\.desktop$//' | paste -sd,); }
[[ $(menu) == net.lutris.ea-app,net.lutris.flat-game ]] || { echo "FAIL: menu entries are '$(menu)' (want EA App's and flat-game's)"; exit 1; }
grep -q '^Exec=env LUTRIS_SKIP_INIT=1 lutris lutris:rungameid/[0-9]*$' "$apps"/net.lutris.ea-app-*.desktop ||
    { echo "FAIL: EA App's menu entry doesn't start it through Lutris: $(cat "$apps"/net.lutris.ea-app-*.desktop)"; exit 1; }
# Its icon and what the dock tells its windows by (Proton: one class for all): its prefix and .exe. A Steam game: Steam's
# icon for it, the one the dock finds a steam_app_<id> window's app by
e=$(cat "$apps"/net.lutris.ea-app-*.desktop)
grep -qx 'Icon=lutris_ea-app' <<<"$e" && grep -qx "X-AgrOS-WinePrefix=$(realpath "$t/Games/ea-app")" <<<"$e" &&
    grep -qx 'X-AgrOS-WineExe=EALauncher.exe' <<<"$e" || { echo "FAIL: EA App's entry lacks its icon, prefix or .exe: $e"; exit 1; }
grep -qx 'Icon=steam_icon_42' "$apps"/net.lutris.flat-game-*.desktop && [[ -s $t/.local/share/icons/hicolor/32x32/apps/steam_icon_42.png ]] ||
    { echo "FAIL: flat-game's entry has no Steam icon: $(grep Icon "$apps"/net.lutris.flat-game-*.desktop)"; exit 1; }
rm "$apps"/net.lutris.ea-app-*.desktop
run
[[ $(menu) == net.lutris.flat-game ]] || { echo "FAIL: a menu entry you deleted was made again: $(menu)"; exit 1; }
python3 -Ic 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("UPDATE games SET installed = 1, runner = '"'wine'"' WHERE slug = '"'gog-galaxy'"'"); c.commit()' "$t/.local/share/lutris/pga.db"
run
[[ $(menu) == net.lutris.flat-game,net.lutris.gog-galaxy ]] || { echo "FAIL: a launcher installed later got no menu entry: '$(menu)'"; exit 1; }
python3 -Ic 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("UPDATE games SET installed = 0 WHERE slug = '"'gog-galaxy'"'"); c.commit()' "$t/.local/share/lutris/pga.db"
run
[[ $(menu) == net.lutris.flat-game ]] || { echo "FAIL: the menu entry of a launcher no longer installed stayed: $(menu)"; exit 1; }
# A home from before, Lutris's own Epic launcher installed in it (AgrOS's is the Flatpak now: not offered, but one
# installed kept working): a game it installed (its manifest's MainGameAppName empty, as Epic writes it now): installed
# in Lutris,
# opening through the launcher, in the menu. An add-on's manifest and an unfinished download don't count; uninstalled in
# the launcher, uninstalled again
egs=$t/Games/epic-games-store
man=$egs/drive_c/ProgramData/Epic/EpicGamesLauncher/Data/Manifests
mkdir -p "$man"
python3 -I - "$t/.local/share/lutris/pga.db" "$egs" <<'P'
import gi, sqlite3, sys
gi.require_version("Gtk", "3.0"); gi.require_version("Gdk", "3.0")
from lutris.config import write_game_config
config = write_game_config("epic-games-store", {"game": {"exe": "drive_c/Epic/EpicGamesLauncher.exe", "prefix": sys.argv[2]}})
c = sqlite3.connect(sys.argv[1])
c.execute("INSERT INTO games (name, slug, installed, runner, directory, configpath) VALUES "
          "('Epic Games Store', 'epic-games-store', 1, 'wine', ?, ?)", (sys.argv[2], config))
c.commit()
P
printf '{"AppName": "game", "MainGameAppName": "", "DisplayName": "Epic Game", "bIsIncompleteInstall": false, "LaunchExecutable": "Binaries/Win64/Game.exe"}' >"$man/A.item"
printf '{"AppName": "dlc", "MainGameAppName": "game", "DisplayName": "Some DLC", "bIsIncompleteInstall": false}' >"$man/B.item"
printf '{"AppName": "synced", "MainGameAppName": "synced", "DisplayName": "Synced", "bIsIncompleteInstall": true}' >"$man/C.item"
run
epic() { python3 -Ic 'import sqlite3, sys; print(",".join(sorted(r[0] for r in sqlite3.connect(sys.argv[1]).execute("SELECT service_id FROM games WHERE service = '"'egs'"' AND installed = 1"))))' "$t/.local/share/lutris/pga.db"; }
[[ $(epic) == game ]] || { echo "FAIL: Epic's installed games in Lutris are '$(epic)' (want game)"; exit 1; }
python3 -I - "$t/.local/share/lutris/pga.db" <<'P' || { echo "FAIL: Epic's installed game doesn't open through the launcher"; exit 1; }
import os, sqlite3, sys, yaml
((config, runner),) = sqlite3.connect(sys.argv[1]).execute("SELECT configpath, runner FROM games WHERE service_id = 'game'").fetchall()
game = yaml.safe_load(open(os.path.expanduser(f"~/.local/share/lutris/games/{config}.yml")))["game"]
assert runner == "wine" and game["args"].endswith("-com.epicgames.launcher://apps/game?action=launch"), (runner, game)
assert game["exe"].endswith("EpicGamesLauncher.exe"), game
P
ls "$apps"/net.lutris.epic-game-*.desktop >/dev/null 2>&1 || { echo "FAIL: Epic's installed game has no menu entry: $(menu)"; exit 1; }
# (its window told apart from the launcher's by its own .exe, not the launcher's it's started through)
grep -qx 'X-AgrOS-WineExe=Game.exe' "$apps"/net.lutris.epic-game-*.desktop ||
    { echo "FAIL: Epic's game's entry names the wrong .exe: $(grep WineExe "$apps"/net.lutris.epic-game-*.desktop)"; exit 1; }
rm "$man/A.item"
run
[[ -z $(epic) ]] || { echo "FAIL: a game uninstalled in Epic's launcher is still installed in Lutris: $(epic)"; exit 1; }
# A Wine game its store's launcher starts (its config's .exe the launcher's): its own program as noted when it ran
# (user/apps.lua's wine-games.tsv) is the one its menu entry names for the dock, not the launcher's
mkdir -p "$t/Games/ea-app/drive_c/Games/Racer" "$t/.local/state/agros" && touch "$t/Games/ea-app/drive_c/Games/Racer/racer.exe"
python3 -I - "$t/.local/share/lutris/pga.db" "$t/Games/ea-app" <<'P'
import gi, sqlite3, sys
gi.require_version("Gtk", "3.0"); gi.require_version("Gdk", "3.0")
from lutris.config import write_game_config
config = write_game_config("racer", {"game": {"exe": "drive_c/EA/EALauncher.exe", "prefix": sys.argv[2]}})
c = sqlite3.connect(sys.argv[1])
c.execute("INSERT INTO games (name, slug, runner, installed, configpath, directory) VALUES ('Racer', 'racer', 'wine', 1, ?, ?)",
          (config, sys.argv[2]))
c.commit()
P
printf 'Racer\t%s\n' "$t/Games/ea-app/drive_c/Games/Racer/racer.exe" >"$t/.local/state/agros/wine-games.tsv"
run
grep -qx 'X-AgrOS-WineExe=racer.exe' "$apps"/net.lutris.racer-*.desktop ||
    { echo "FAIL: a game its launcher starts names the launcher for the dock: $(grep WineExe "$apps"/net.lutris.racer-*.desktop)"; exit 1; }
# One run at a time (agros-welcome's and lutris-library.path's overlapped): another holding its lock, this one waits
flock "$XDG_RUNTIME_DIR/lutris-library.lock" sleep 3 &
sleep 0.5
start=$SECONDS; run
((SECONDS - start >= 2)) || { echo "FAIL: lutris-library ran beside another run (its lock not waited for)"; exit 1; }
wait
# The Epic Flatpak's installs (its installations.jsonl: a header line, then one a game): installed in Lutris, opening
# through the Flatpak by Epic's link; an unfinished one not; one the Flatpak no longer has not installed again
ej=$t/.var/app/com.epicgames.launcher/data/com.epicgames.eglv2/installations.jsonl
mkdir -p "${ej%/*}"
printf '%s\n' '{"version":1,"entries":0}' \
    '{"complete":true,"dir":"/g/Game","namespace":"ns","itemId":"it","artifactId":"game","platform":"Windows"}' \
    '{"complete":false,"dir":"/g/Syn","namespace":"ns","itemId":"i2","artifactId":"synced","platform":"Windows"}' >"$ej"
run
python3 -I - "$t/.local/share/lutris/pga.db" <<'P' || { echo "FAIL: the Epic Flatpak's installed game not installed in Lutris through it"; exit 1; }
import os, sqlite3, sys, yaml
c = sqlite3.connect(sys.argv[1])
rows = dict(c.execute("SELECT service_id, installed FROM games WHERE service = 'egs' AND service_id IN ('game', 'synced')"))
assert rows == {"game": 1, "synced": 0}, rows
(runner, config), = c.execute("SELECT runner, configpath FROM games WHERE service = 'egs' AND service_id = 'game'")
game = yaml.safe_load(open(os.path.expanduser(f"~/.local/share/lutris/games/{config}.yml")))["game"]
assert runner == "linux" and game["args"] == ("run com.epicgames.launcher "
                                              "com.epicgames.launcher://apps/ns%3Ait%3Agame?action=launch&silent=true"), game
P
printf '%s\n' '{"version":1,"entries":0}' >"$ej"
run
[[ $(python3 -Ic 'import sqlite3, sys; print(*sqlite3.connect(sys.argv[1]).execute("SELECT installed, coalesce(runner, '"'-'"') FROM games WHERE service = '"'egs'"' AND service_id = '"'game'"'").fetchone())' "$t/.local/share/lutris/pga.db") == "0 -" ]] ||
    { echo "FAIL: a game the Epic Flatpak uninstalled still installed in Lutris"; exit 1; }
# Every game on the latest GE-Proton (Lutris's "ge-proton"): one on CachyOS's Proton or a set GE-Proton build moved,
# the Wine runner's default too, the rest of each config kept; another Wine kept
g=$t/.local/share/lutris/games r=$t/.local/share/lutris/runners
mkdir -p "$g" "$r"
printf 'game:\n  exe: a.exe\nwine:\n  version: proton-cachyos-slr\n  dxvk: true\n' >"$g/cachy-1.yml"
printf 'wine:\n  version: GE-Proton11-6\n' >"$g/pinned-1.yml"
printf 'wine:\n  version: lutris-7.2\n' >"$g/other-1.yml"
printf 'wine:\n  version: proton-cachyos-slr\n' >"$r/wine.yml"
run
python3 -I - "$g" "$r" <<'P' || { echo "FAIL: games not moved to the latest GE-Proton as they should be"; exit 1; }
import sys, yaml
g, r = sys.argv[1:]
v = lambda p: yaml.safe_load(open(p))["wine"]["version"]
assert yaml.safe_load(open(f"{g}/cachy-1.yml")) == {"game": {"exe": "a.exe"}, "wine": {"version": "ge-proton", "dxvk": True}}
assert v(f"{g}/pinned-1.yml") == "ge-proton" and v(f"{r}/wine.yml") == "ge-proton"
assert v(f"{g}/other-1.yml") == "lutris-7.2"
P
echo "ok lutris-library"
