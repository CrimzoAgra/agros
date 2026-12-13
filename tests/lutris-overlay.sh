#!/usr/bin/env bash
# The Lutris launcher in a throwaway home: the overlay applies to the installed Lutris, launches at once share one
# build, and the patched copy is what runs (lutris --version: no window)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
[[ -x /usr/bin/lutris ]] || { echo "skip lutris-overlay (Lutris not installed)"; exit 0; }
mkdir -p "$t/.local/share" "$t/bin"
# Your Settings app choices don't reach the test: every change on, unless one is named. The launcher's stamp reads them
# from ~/.config/dots/settings.json, the patch from dots-settings: both from the same file here
settings() { mkdir -p "$t/.config/dots"; if (($#)); then echo "{\"lutris.$1\": false}"; else echo "{}"; fi >"$t/.config/dots/settings.json"; }
settings
printf '#!/bin/sh\ncat %s/.config/dots/settings.json\n' "$t" >"$t/bin/dots-settings"; chmod +x "$t/bin/dots-settings"
cp -R "$here/.local/share/lutris-overlay" "$t/.local/share/"
printf '#!/bin/sh\necho "$*" >>%s/notified\n' "$t" >"$t/bin/notify-send"; chmod +x "$t/bin/notify-send"
# (its warnings, dots-warn's, in the foreground: said before the checks below look)
printf '#!/bin/sh\n[ "$1" = -f ] && shift\nexec "$@"\n' >"$t/bin/setsid"; chmod +x "$t/bin/setsid"
# (in the home's bin: the programs it runs, lutris-covers and dots-warn, are the ones beside itself)
mkdir -p "$t/.local/bin" && cp "$here/.local/bin/"{lutris,dots-warn,notify-when-up} "$t/.local/bin/"
run() { HOME=$t XDG_CACHE_HOME=$t/cache PATH=$t/bin:$PATH DOTS_SETTINGS=$t/bin/dots-settings "$t/.local/bin/lutris" --version 2>&1; }

for _ in 1 2 3; do run >/dev/null & done; wait
[[ ! -e $t/notified ]] || fail "a launch reported the overlay off: $(cat "$t/notified")"

# Battle.net (bnet_login): the account site's names to Lutris's games; a game that left Battle.net, an unknown one: none
bnet_check() {
HOME=$t XDG_CACHE_HOME=$t/cache python3 -I - "$t/cache/lutris-overlay" "$t" <<'P' || fail "Battle.net names matched wrong"
import json, os, sys
sys.path.insert(0, sys.argv[1])
os.makedirs(sys.argv[2] + "/cache/lutris", exist_ok=True)
import lutris.gui.application  # noqa: F401 (Gtk versions, as Lutris loads them)
from lutris.services import battlenet as bn
s = bn.BattleNetService.__new__(bn.BattleNetService)
s.owned_path = sys.argv[2] + "/owned.json"
json.dump(["Overwatch®", "World of Warcraft®", "Diablo® III", "Hearthstone®", "Destiny 2", "Some New Game"],
          open(s.owned_path, "w"))
os.utime(s.owned_path, (0, 0))
s._refresh = lambda: None  # no network: the kept list
saved = []
bn.BattleNetGame.save = lambda self: saved.append(self.appid)
s.load()
want = ["d3", "hsb", "pro", "wow", "wow_classic", "wow_classic_era"]
assert sorted(saved) == want, sorted(saved)
P
}
bnet_check

# An Epic access token past its time renewed with the refresh token before the library is asked for (older Lutris used
# the expired one: "EGS Token expired" from a day and a half after signing in; AgrOS's egs_refresh did it, Lutris does
# it itself since 0.5.23); one still good used as it is
HOME=$t XDG_CACHE_HOME=$t/cache python3 -I - "$t/cache/lutris-overlay" "$t" <<'P' || fail "an expired Epic login not renewed"
import os, sys
sys.path.insert(0, sys.argv[1])
os.makedirs(sys.argv[2] + "/cache/lutris", exist_ok=True)
import lutris.gui.application  # noqa: F401
from lutris.services import egs
s = egs.EpicGamesStoreService.__new__(egs.EpicGamesStoreService)
posted = []


class Reply:
    status_code = 200

    def __init__(self, j):
        self.j = j

    def json(self):
        return self.j


class Session:
    headers = {}

    def post(self, url, data, auth):
        posted.append(data["grant_type"])
        return Reply({"access_token": "new", "refresh_token": "r2", "expires_at": "2999-01-01T00:00:00.000Z"})

    def get(self, url):
        # (as Epic answers: the expired token refused; Lutris 0.5.23 renews on that itself)
        return Reply({"errorMessage": "expired"} if self.headers.get("Authorization") == "bearer old" else {"account_id": "x"})


s.session, s.token_path = Session(), sys.argv[2] + "/egs.token"
s.session_data = {"access_token": "old", "refresh_token": "r1", "expires_at": "2020-01-01T00:00:00.000Z"}
s.resume_session()
assert posted == ["refresh_token"] and s.session.headers["Authorization"] == "bearer new", (posted, s.session.headers)
s.resume_session()
assert posted == ["refresh_token"], "a good token renewed again"
P

# egs_flatpak: installing an Epic game with the Epic Flatpak there opens its install in the Flatpak, by Epic's link
# (Lutris's own Epic launcher not involved); with no Flatpak, Lutris's own way
mkdir -p "$t/egsbin"
printf '#!/bin/sh\necho "$*" >>%q\n[ "$1" != info ] || [ -n "$EPIC" ]\n' "$t/egs-calls" >"$t/egsbin/flatpak"; chmod +x "$t/egsbin/flatpak"
EPIC=1 HOME=$t XDG_CACHE_HOME=$t/cache PATH=$t/egsbin:$PATH python3 -I - "$t/cache/lutris-overlay" <<'P' || fail "an Epic game's install not opened in the Epic Flatpak"
import json, sys, time
sys.path.insert(0, sys.argv[1])
import lutris.gui.application  # noqa: F401
from lutris.services import egs
s = egs.EpicGamesStoreService.__new__(egs.EpicGamesStoreService)
s.install({"appid": "Cowbird", "details": json.dumps({"namespace": "ns", "catalogItemId": "it"})})
P
for _ in 1 2 3 4 5 6 7 8 9 10; do grep -q '^run ' "$t/egs-calls" 2>/dev/null && break; sleep 0.2; done
grep -qxF 'run com.epicgames.launcher com.epicgames.launcher://apps/ns%3Ait%3ACowbird?action=install' "$t/egs-calls" ||
    fail "the Epic Flatpak not asked to install it: $(cat "$t/egs-calls" 2>/dev/null)"

# sections: a full row of covers has as much room on its right as on its left (the scrollbar, drawn over the grid on
# the right, covered the last column's edge), and fits the window at a few widths, each width set after another (the
# grid kept its items' old width: grown covers ran off the right edge). Drawn on GTK's own headless display (broadwayd,
# gtk3's: the tests have no desktop), its web port on this machine only
broadwayd --address 127.0.0.1 :57 >/dev/null 2>&1 & on_exit "kill $!"
for _ in {1..50}; do [[ -S $XDG_RUNTIME_DIR/broadway58.socket ]] && break; sleep 0.1; done
GDK_BACKEND=broadway BROADWAY_DISPLAY=:57 HOME=$t XDG_CACHE_HOME=$t/cache XDG_DATA_HOME=$t/.local/share XDG_CONFIG_HOME=$t/.config \
    python3 -I - "$t/cache/lutris-overlay" <<'P' || fail "the covers' row not centred in the window"
import sys
sys.path.insert(0, sys.argv[1])
import lutris.gui.application  # noqa: F401
from gi.repository import Gtk
from lutris.gui.views import COL_INSTALLED, COL_NAME
from lutris.gui.views.sections import SectionedGridView
from lutris.gui.views.store import GameStore
from lutris.services.base import LutrisCoverartMedium
store = GameStore(None, LutrisCoverartMedium())
for i in range(40):
    row = [None] * store.store.get_n_columns()
    for c in range(len(row)):
        kind = store.store.get_column_type(c).name
        # (any number type a column has: Lutris 0.5.23 added one besides gint)
        row[c] = {"gchararray": "", "gboolean": True, "gdouble": 0.0, "gfloat": 0.0}.get(kind, 0 if "int" in kind or "long" in kind else [])
    row[0], row[1], row[COL_NAME], row[COL_INSTALLED] = str(i), f"g{i}", f"Game {i}", True
    store.store.append(row)
win, scrolled = Gtk.Window(), Gtk.ScrolledWindow()  # (on the headless display; as Lutris's window holds its view)
grid = SectionedGridView(store)
scrolled.add(grid)
win.add(scrolled)
for width in (1920, 900, 1356, 1700):
    win.resize(width, 600)
    win.show_all()
    for _ in range(50):
        while Gtk.events_pending():
            Gtk.main_iteration()
    view = grid.sections[0].view
    # (the row as GTK lays it out with the item width given: margins, each item with its padding and its widest cell's
    # own on both sides, the gaps between. Left out, the title's 2 px ran a row of 7 covers 28 px off the right edge)
    ex, n, w = grid.sections[0].expander, view.get_columns(), view.get_item_width()
    xpad = max(view.image_renderer.get_padding()[0], view.text_renderer.get_padding()[0])
    row = 2 * view.get_margin() + n * (w + 2 * (view.get_item_padding() + xpad)) + (n - 1) * view.get_column_spacing()
    slack = grid.get_allocated_width() - ex.get_margin_start() - ex.get_margin_end() - row  # (its visible width)
    assert xpad > 0, "test setup: the cover cell has no padding of its own to count"
    assert w == view.image_renderer._expected_width, ("the item width not the covers'", w)
    assert ex.get_margin_start() == ex.get_margin_end() >= 12, "not as much room on the right as on the left"
    assert 0 <= slack < n, (width, grid.get_allocated_width(), n, w, slack)
P

# revive_installed: a store game uninstalled in Lutris, then found installed again by its store's scan (Epic here):
# its old entry is installed again (same id, so its playtime stays), not left "not installed"
HOME=$t XDG_CACHE_HOME=$t/cache XDG_DATA_HOME=$t/.local/share XDG_CONFIG_HOME=$t/.config python3 -I - "$t/cache/lutris-overlay" <<'P2' || fail "an uninstalled Epic game found again isn't installed again"
import sys
sys.path.insert(0, sys.argv[1])
import lutris.gui.application  # noqa: F401
from lutris import settings
from lutris.database import sql
from lutris.database.schema import syncdb
from lutris.startup import init_dirs
from lutris.database.games import add_game, get_game_by_field
from lutris.services.egs import EpicGamesStoreService
init_dirs(); syncdb()
sql.db_insert(settings.DB_PATH, "service_games", {"service": "egs", "appid": "Fortnite", "name": "Fortnite", "slug": "fortnite"})
launcher = {"configpath": "egs-launcher", "runner": "wine", "directory": "/prefix"}
old = add_game(name="Fortnite", slug="fortnite", installed=0, runner="", installer_slug="fortnite-egs", playtime=5.0,
               service="egs", service_id="Fortnite")
EpicGamesStoreService().install_from_egs(launcher, {"AppName": "Fortnite"})
games = sql.db_select(settings.DB_PATH, "games", condition=("service", "egs"))
assert len(games) == 1 and str(games[0]["id"]) == str(old), games  # (an id as text from Lutris 0.5.23)
g = get_game_by_field(old, "id")
assert g["installed"] == 1 and g["runner"] == "wine" and g["playtime"] == 5.0 and g["configpath"], g
P2
[[ -f $t/cache/lutris-overlay/stamp && ! -e $t/cache/lutris-overlay.failed ]] || fail "no build"
[[ -z $(compgen -G "$t/cache/lutris-overlay.new.*") ]] || fail "temp builds left"
for f in "$t"/cache/lutris-overlay/lutris/gui/widgets/cellrenderers.py "$t"/cache/lutris-overlay/lutris/gui/lutriswindow.py; do
    [[ ! -L $f ]] || fail "${f##*/} not patched"
    python3 -m py_compile "$f" || fail "${f##*/} doesn't compile"
done
out=$(run); grep -qi lutris <<<"$out" || fail "the patched copy doesn't start: $out"
# Not rebuilt while the patched Lutris runs (its folder swapped under it): only once it has closed
before=$(cat "$t/cache/lutris-overlay/stamp")
# (its command line with the interpreter its first line names by path, "#!/usr/bin/python", and through "env python3")
for py in /usr/bin/python python3; do
    (exec -a "$py $t/cache/lutris-overlay/bin/lutris" sleep 30) & fake=$!
    settings rounded_covers
    run >/dev/null
    [[ $(cat "$t/cache/lutris-overlay/stamp") == "$before" ]] || fail "rebuilt under the running Lutris ($py)"
    kill "$fake"; wait "$fake" 2>/dev/null || true
    settings
done
settings rounded_covers
run >/dev/null
[[ $(cat "$t/cache/lutris-overlay/stamp") != "$before" ]] || fail "not rebuilt once Lutris had closed"
settings; run >/dev/null
grep -q '"library-refresh"' "$t/cache/lutris-overlay/lutris/gui/application.py" || fail "the library-refresh action isn't in the build"
grep -q '".hidden", "Launchers"' "$t/cache/lutris-overlay/lutris/gui/widgets/status_icon.py" && grep -q 'tray.refresh_menu' "$t/cache/lutris-overlay/lutris/gui/application.py" ||
    fail "the tray menu still leaves games out (tray_games)"
# ...and with no games in it (store launchers only), no separator over Show Lutris at its top
grep -qx '            menu.append(Gtk.SeparatorMenuItem())' <<<"$(grep -A1 -x '        if installed_games:  # lutris-overlay: tray_games' "$t/cache/lutris-overlay/lutris/gui/widgets/status_icon.py")" ||
    fail "the tray menu with no games starts with a separator"
HOME=$t python3 -I - "$t/cache/lutris-overlay" "$t" <<'P' || fail "the patched Lutris doesn't find Flathub's Steam in .local/share/Steam"
import os, sys
sys.path.insert(0, sys.argv[1])
os.makedirs(sys.argv[2] + "/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps")
from lutris.util.steam.config import get_steamapps_dirs
assert any(d.endswith("/.local/share/Steam/steamapps") for d in get_steamapps_dirs()), list(get_steamapps_dirs())
P
# The Rockstar source (rockstar_source): registered, on by default; the account's games (gamesOwned, as a list or one
# string) to Lutris's, none before signing in
rockstar_check() {
HOME=$t XDG_CACHE_HOME=$t/cache python3 -I - "$t/cache/lutris-overlay" <<'P' || fail "the Rockstar source isn't right in the patched Lutris"
import json, os, sys
sys.path.insert(0, sys.argv[1])
import lutris.gui.application  # noqa: F401 (Gtk versions, as Lutris loads them)
from lutris.services import DEFAULT_SERVICES, SERVICES
from lutris.services import signin
from lutris.services.rockstar import RockstarGame
assert "rockstar" in SERVICES and "rockstar" in DEFAULT_SERVICES
s = SERVICES["rockstar"]()
os.makedirs(os.path.dirname(s.owned_path), exist_ok=True)
if os.path.exists(s.owned_path):
    os.remove(s.owned_path)  # (a run before)
saved = []
RockstarGame.save = lambda self: saved.append(self.appid)
assert s.load() == [] and not saved  # not signed in: nothing
assert s.owned_names({"x": {"gamesOwned": "GTAV|RDR2"}}) == ["GTAV", "RDR2"]
assert s.owned_names({"gamesOwned": ["Max Payne 3", {"name": "L.A. Noire"}]}) == ["Max Payne 3", "L.A. Noire"]
assert s.owned_names({"memberId": 1}) is None
json.dump(["GTAV", "Red Dead Redemption 2", "gta trilogy", "Some New Game"], open(s.owned_path, "w"))
s.load()
assert sorted(saved) == ["gta3de", "gta5", "gtasade", "gtavcde", "rdr2"], saved
# A reload that read the list again: saved whole (a temp file renamed over the old one), then listed
os.utime(s.owned_path, (0, 0))
s._refresh = lambda: ["Max Payne 3"]
replaced, real = [], os.replace
signin.os.replace = lambda a, b: replaced.append((a, b)) or real(a, b)
saved.clear()
s.load()
assert replaced == [(s.owned_path + ".tmp", s.owned_path)] and not os.path.exists(s.owned_path + ".tmp"), replaced
assert json.load(open(s.owned_path)) == ["Max Payne 3"] and saved == ["mp3"], saved
# Odd data never raises: an id that's a number, a kept list with null and numbers in it; handed-over data that isn't
# JSON ends the sign-in (no window left on the hand-over page, no unseen reload waiting 45 s)
assert s.owned_names({"gamesOwned": [{"id": 5}, "GTAV"]}) == ["5", "GTAV"]
json.dump([None, 5, "GTAV"], open(s.owned_path, "w"))
saved.clear()
s.load()
assert saved == ["gta5"], saved
class View:
    handlers = {}
    def connect(self, signal, handler): self.handlers[signal] = handler
class Request:
    def get_uri(self): return s.hand_over + "d=%7Bnot-json"
ended, logged = [], []
# (its traceback caught here, not printed: what's logged is checked instead)
signin.logger.exception = lambda msg, *a: logged.append(msg % a)
s._watch(View(), ended.append)
View.handlers["resource-load-started"](None, None, Request())
assert ended == [None], ended
assert logged == ["Rockstar: the handed-over games couldn't be read"], logged
# ...caught as it's asked for and never sent (the account's data, its name and email, went to the site in its address);
# any other page let through
class Action:
    def __init__(self, url): self.url = url
    def get_request(self): return type("R", (), {"get_uri": lambda r: self.url})()
class Decision:
    def __init__(self, url): self.url, self.ignored = url, False
    def get_navigation_action(self): return Action(self.url)
    def ignore(self): self.ignored = True
names_seen = []
s._names = lambda data: names_seen.append(data) or ["GTAV"]
ended.clear()
s._watch(View(), ended.append)
nav = signin.WebKit2.PolicyDecisionType.NAVIGATION_ACTION
d = Decision(s.hand_over + "d=%7B%22data%22%3A%7B%7D%7D")
assert View.handlers["decide-policy"](None, d, nav) is True and d.ignored, "the hand-over let through to the site"
assert ended == [["GTAV"]] and names_seen == [{"data": {}}], (ended, names_seen)
other = Decision("https://www.rockstargames.com/account")
assert View.handlers["decide-policy"](None, other, nav) is False and not other.ignored, "another page stopped"
# A game's entry: the launcher's config with its exe a batch file in the prefix, which starts the game through the
# launcher when it's installed (-launchTitleInFolder), else opens the launcher; the launcher outside the prefix: as it is
import tempfile
from lutris.services import rockstar
pfx = tempfile.mkdtemp()
exe = os.path.join(pfx, "drive_c/Program Files/Rockstar Games/Launcher/Launcher.exe")
os.makedirs(os.path.dirname(exe))
c = rockstar.title_config({"game": {"prefix": pfx, "exe": exe, "args": "-x"}, "wine": {"version": "w"}}, "rdr2")
assert c["wine"] == {"version": "w"} and c["game"]["args"] == "" and c["game"]["exe"] == pfx + "/drive_c/agros/rockstar-rdr2.bat", c
bat = open(c["game"]["exe"], newline="").read()
assert "\r\n" in bat and 'Rockstar Games\\Red Dead Redemption 2" /v InstallFolder' in bat, bat
assert '("C:\\Program Files\\Rockstar Games\\Launcher\\Launcher.exe" -launchTitleInFolder "%F%")' in bat, bat
outside = {"game": {"prefix": pfx, "exe": "/opt/Launcher.exe"}}
assert rockstar.title_config(outside, "rdr2") == outside
P
}
rockstar_check
# The sidebar: Launchers a Library row, the sources' icons drawn like the covers' (store_icons)
grep -q '"Launchers",' "$t/cache/lutris-overlay/lutris/gui/widgets/sidebar.py" || fail "Launchers isn't a Library row"
grep -q '_store_icon(service) or' "$t/cache/lutris-overlay/lutris/gui/widgets/sidebar.py" || fail "the sidebar's source icons aren't the covers'"
grep -q 'def on_sync_all_clicked' "$t/cache/lutris-overlay/lutris/gui/lutriswindow.py" || fail "no sync-all button in the header"
grep -q "size = (176, 264)" "$t/cache/lutris-overlay/lutris/services/base.py" || fail "covers aren't 2:3 (tall_covers)"
grep -q "size = (176, 264)" "$t/cache/lutris-overlay/lutris/services/rockstar.py" || fail "Rockstar covers aren't 2:3 (tall_covers)"
cp "$t/.local/share/lutris-overlay/patch.py" "$t/patch.orig" && cp "$t/.local/share/lutris-overlay/sections.py" "$t/sections.orig"

# A change switched off in the Settings app stays out of the build (a rebuild, not a warning); back on, it's back
settings launchers_apart
run >/dev/null
[[ ! -e $t/notified ]] || fail "a change switched off was reported: $(cat "$t/notified")"
grep -q launchers_apart "$t/cache/lutris-overlay/lutris/gui/lutriswindow.py" && fail "a change switched off (launchers_apart) is still in the build"
settings
run >/dev/null
grep -q launchers_apart "$t/cache/lutris-overlay/lutris/gui/lutriswindow.py" || fail "a change switched back on isn't back in the build"

# Battle.net's sign-in and Rockstar share signin.py: each works with the other switched off
build=$t/cache/lutris-overlay/lutris
settings rockstar_source
run >/dev/null
[[ ! -e $build/services/rockstar.py && -f $build/services/signin.py ]] || fail "rockstar_source off: rockstar.py in the build, or signin.py not"
out=$(run); grep -qi lutris <<<"$out" || fail "the build without rockstar_source doesn't start: $out"
bnet_check
settings bnet_login
run >/dev/null
grep -q lutris-owned "$build/services/battlenet.py" && fail "bnet_login switched off is still in the build"
[[ -f $build/services/signin.py ]] || fail "bnet_login off: signin.py not in the build (Rockstar needs it)"
out=$(run); grep -qi lutris <<<"$out" || fail "the build without bnet_login doesn't start: $out"
rockstar_check
settings
run >/dev/null

# An optional change that no longer fits: left out (its file not half-patched), the rest still on, and said so
sed -i 's/^def rounded_covers():/def rounded_covers():\n    edit("gui\/widgets\/cellrenderers.py", "class ", "class ")\n    raise Miss("cover anchor gone")/' \
    "$t/.local/share/lutris-overlay/patch.py"
run >/dev/null
[[ $(cat "$t/cache/lutris-overlay/stamp" 2>/dev/null) && ! -e $t/cache/lutris-overlay.failed ]] || fail "an optional miss failed the build"
grep -q "some of your changes are off Covers with rounded corners" "$t/notified" || fail "an optional miss wasn't reported: $(cat "$t/notified")"
[[ -L $t/cache/lutris-overlay/lutris/gui/lutriswindow.py ]] && fail "an optional miss turned the other changes off"
out=$(run); grep -qi lutris <<<"$out" || fail "the build without one change doesn't start: $out"
rm -f "$t/notified"; cp "$t/patch.orig" "$t/.local/share/lutris-overlay/patch.py"

# Patched but no longer loading (it uses something an update renamed): plain Lutris, said so
echo 'import lutris.renamed_in_an_update' >>"$t/.local/share/lutris-overlay/sections.py"
run >/dev/null || true
grep -q "renamed_in_an_update" "$t/notified" || fail "a patched Lutris that doesn't load wasn't reported: $(cat "$t/notified" 2>&1)"
[[ -e $t/cache/lutris-overlay.failed ]] || fail "a patched Lutris that doesn't load was kept"
rm -f "$t/notified"; cp "$t/sections.orig" "$t/.local/share/lutris-overlay/sections.py"

# The start-up checks' call renamed in an update (startup_once's end): the build fails, the rest of the file not taken
# into the once-only block
src=$(python3 -Ic 'import sysconfig; print(sysconfig.get_path("purelib"))')/lutris
cp -R "$src" "$t/src" && sed -i '/^        run_all_checks(/d' "$t/src/gui/application.py"
mkdir "$t/root" && cp -as "$t/src" "$t/root/lutris"
out=$(DOTS_SETTINGS=$t/bin/dots-settings python3 -I "$t/.local/share/lutris-overlay/patch.py" "$t/src" "$t/root" 2>&1) &&
    fail "a start-up block with no run_all_checks was patched"
[[ $out == *"start-up block not found"* ]] || fail "a missing run_all_checks wasn't the reason: $out"

# A change that no longer fits (after an update): plain Lutris starts, not the old build
echo 'raise SystemExit("anchor gone")' >>"$t/.local/share/lutris-overlay/patch.py"
printf '#!/bin/sh\necho "$0 $*" >>%s/started\n' "$t" >"$t/fake"; chmod +x "$t/fake"
cp "$t/fake" "$t/cache/lutris-overlay/bin/lutris"   # the old build, if it were started
run >/dev/null || true
[[ ! -e $t/started ]] || fail "the old build started after a failed rebuild"
grep -q "anchor gone" "$t/notified" || fail "the failure wasn't reported"
# (after the rebuilds above: the build each swapped out, and the failed one, taken away)
[[ -z $(compgen -G "$t/cache/lutris-overlay.new.*") ]] || fail "temp builds left after rebuilds"
# Lutris's icons half fetched (its first start offline): they and the runtime list go, so Lutris fetches them again;
# whole, both kept
icons=$t/.local/share/lutris/runtime/icons/hicolor/scalable/apps; mkdir -p "$icons" "$t/cache/lutris"
touch "$icons/wine.svg" "$t/cache/lutris/versions.json"
run >/dev/null
[[ ! -e ${icons%%/hicolor*} && ! -e $t/cache/lutris/versions.json ]] || fail "half-fetched icons kept"
mkdir -p "$icons"; touch "$icons/steam.svg" "$t/cache/lutris/versions.json"
run >/dev/null
[[ -e $icons/steam.svg && -e $t/cache/lutris/versions.json ]] || fail "whole icons taken away"
# The library changed: lutris-covers runs, and the library is marked checked only when it got through (offline: the
# next start looks again); Lutris's data under XDG_DATA_HOME when that's set
checked=$t/cache/lutris/covers-checked; mkdir -p "$t/.local/bin" "$t/xdg/lutris" "$t/.local/share/lutris"; rm -f "$checked"
# (it notes the background job it runs in, its parent: what's checked once that has finished)
covers() { rm -f "$t/covers-ran"; printf '#!/bin/sh\necho $PPID >%s/ran.tmp && mv %s/ran.tmp %s/covers-ran\nexit %s\n' "$t" "$t" "$t" "$1" >"$t/.local/bin/lutris-covers"
    chmod +x "$t/.local/bin/lutris-covers"; }
waitfor() { for _ in {1..50}; do [[ -e $1 ]] && return; sleep 0.1; done; return 1; }
touch "$t/.local/share/lutris/pga.db"; covers 1; run >/dev/null
waitfor "$t/covers-ran" || fail "lutris-covers didn't run for a changed library"
# (a zombie is done too: CI's container's process 1 doesn't reap the detached job, and kill -0 still finds it)
job=$(cat "$t/covers-ran")
for _ in {1..50}; do [[ $(awk '$1 == "State:" {print $2}' "/proc/$job/status" 2>/dev/null) == [^Z]* ]] || break; sleep 0.1; done
[[ ! -e $checked ]] || fail "the library marked checked after lutris-covers failed"
covers 0; run >/dev/null
waitfor "$checked" || fail "the library not marked checked after lutris-covers got through"
touch -d '+1 min' "$t/xdg/lutris/pga.db"; covers 0; XDG_DATA_HOME=$t/xdg run >/dev/null
waitfor "$t/covers-ran" || fail "a library under XDG_DATA_HOME wasn't looked at"
# One at a time: a start while lutris-covers still runs (a first run over a big library takes minutes) starts no other
# (it runs until let go, not for a set time: on a busy CI runner the second start came after a 2 s one had ended)
printf '#!/bin/sh\necho . >>%s/covers-runs\nwhile [ ! -e %s/covers-go ]; do sleep 0.1; done\nexit 1\n' "$t" "$t" >"$t/.local/bin/lutris-covers"
touch -d '+2 min' "$t/.local/share/lutris/pga.db"
run >/dev/null; run >/dev/null; waitfor "$t/covers-runs"; sleep 1
[[ $(wc -l <"$t/covers-runs") == 1 ]] || fail "lutris-covers run $(wc -l <"$t/covers-runs") times at once"
touch "$t/covers-go"; timeout 10 flock "$checked.lock" true
# Its key added since the last look (a restore brought it back): looked at again, the library unchanged
touch -d '-10 min' "$t/.local/share/lutris/pga.db"; touch -d '-5 min' "$checked"
echo key >"$t/.config/dots/steamgriddb.key"; covers 0; run >/dev/null
waitfor "$t/covers-ran" || fail "a key added since the last look didn't get lutris-covers run"

# ...and on Lutris's main (the next release: a change there that breaks one shows here first, as Caelestia's main does in
# caelestia-overlay); an optional one left out only warns, any other one failing is said, the store pages' fix too. Said
# (ahead, lib.sh), not a failure: the installed Lutris's checks above are the ones that count
# services_on_desktop: a program's own services (Epic's updater, one sharing a process) flagged interactive before a Wine
# start, so what they start has the desktop's Vulkan; Wine's own, a driver and one flagged already left; Epic's overlay
# turned off; nothing to do, the file not written
mkdir -p "$t/pfx"
cat >"$t/pfx/system.reg" <<'REG'
WINE REGISTRY Version 2

[System\\ControlSet001\\Services\\EpicGamesUpdater] 1793451240
#time=1dd6936e68f8cf6
"ImagePath"=str(2):"\"C:\\Program Files\\Epic Games\\Launcher\\Portal\\Binaries\\Win64\\EpicGamesUpdater.exe\""
"Start"=dword:00000003
"Type"=dword:00000010

[System\\ControlSet001\\Services\\Shared] 1793451240
"ImagePath"="C:\\Program Files\\Shared\\host.exe"
"Type"=dword:00000020

[System\\ControlSet001\\Services\\Eventlog] 1792432430
"ImagePath"=str(2):"C:\\windows\\system32\\svchost.exe -k LocalServiceNetworkRestricted"
"Type"=dword:00000010

[System\\ControlSet001\\Services\\SomeDriver] 1792432430
"ImagePath"=str(2):"C:\\Program Files\\Some\\drv.sys"
"Type"=dword:00000001

[System\\ControlSet001\\Services\\Already] 1792432430
"ImagePath"=str(2):"C:\\Program Files\\Already\\svc.exe"
"Type"=dword:00000110

[Software\\Wow6432Node\\Epic Games\\EOS] 1795208276
#time=1dd7931d12fe44a
"MSIProductCode"="{065C945C-8A1E-47EE-8367-B4615DE97A32}"
"OverlayPath"="C:\\Program Files (x86)\\Epic Games\\Epic Online Services\\managedArtifacts\\98bc"

[Software\\Other] 1
"OverlayPath"="kept"
REG
HOME=$t XDG_CACHE_HOME=$t/cache python3 -I - "$t/cache/lutris-overlay" "$t/pfx" <<'P' || fail "services_on_desktop flagged the wrong services"
import os, re, sys
sys.path.insert(0, sys.argv[1])
from lutris.util.wine.services import services_on_desktop
reg = os.path.join(sys.argv[2], "system.reg")
services_on_desktop(sys.argv[2])
text = open(reg).read()
types = dict(re.findall(r'Services\\\\(\w+)\] [^\n]*\n(?:(?!\[)[^\n]*\n)*?"Type"=dword:(\w+)', text))
assert types == {"EpicGamesUpdater": "00000110", "Shared": "00000120", "Eventlog": "00000010", "SomeDriver": "00000001",
                 "Already": "00000110"}, types
assert '"Start"=dword:00000003' in text and "#time=1dd6936e68f8cf6" in text
# Epic's overlay off (its path gone, the key's other values kept); another key's value of that name left
assert "managedArtifacts" not in text and '"MSIProductCode"' in text and '"OverlayPath"="kept"' in text, text[-400:]
mtime = os.stat(reg).st_mtime_ns
os.utime(reg, ns=(0, 0))
services_on_desktop(sys.argv[2])
assert os.stat(reg).st_mtime_ns == 0, "written with nothing to change"
services_on_desktop(sys.argv[2] + "/missing")  # (no prefix yet: nothing, no error)
# Wine's standalone tray window off (ShowSystray=0 in user.reg's Explorer key): added to the key, its other values and
# the next key kept; a prefix without the key gets it; once there, not written again
user = os.path.join(sys.argv[2], "user.reg")
head = 'WINE REGISTRY Version 2\n\n[Console] 1\n"CloseOnExit"=dword:00000001\n\n'
explorer = "[Software\\\\Wine\\\\Explorer]"
open(user, "w").write(head + explorer[:-1] + '] 1\n"ShowSystray"=dword:00000001\n"Other"="x"\n\n'
                      + explorer[:-1] + '\\\\Desktops] 1\n"Default"="1920x1080"\n')
services_on_desktop(sys.argv[2])
text = open(user).read()
want = explorer[:-1] + '] 1\n"Other"="x"\n"ShowSystray"=dword:00000000\n\n' + explorer[:-1] + '\\\\Desktops] 1\n"Default"'
assert want in text and text.startswith(head) and text.count("ShowSystray") == 1, text
os.utime(user, ns=(0, 0))
services_on_desktop(sys.argv[2])
assert os.stat(user).st_mtime_ns == 0, "user.reg written with nothing to change"
open(user, "w").write(head)
services_on_desktop(sys.argv[2])
text = open(user).read()
assert text.startswith(head) and re.fullmatch(r'\n\n\[Software\\\\Wine\\\\Explorer\] \d+\n"ShowSystray"=dword:00000000\n',
                                               text[len(head) - 2:]), text
P
grep -q 'services_on_desktop(prefix_path)' "$t/cache/lutris-overlay/lutris/runners/wine.py" ||
    fail "Lutris's Wine start doesn't flag the prefix's services (services_on_desktop not in its prelaunch)"
# desktop_value_only: the virtual desktop turned off (every launch without one) takes out its value alone, Wine's
# ShowSystray=0 beside it kept (Lutris emptied the whole Explorer key: Wine's tray window came back over the game)
mkdir -p "$t/vd"
printf 'WINE REGISTRY Version 2\n\n[Software\\\\Wine\\\\Explorer] 1\n"Desktop"="WineDesktop"\n"ShowSystray"=dword:00000000\n' >"$t/vd/user.reg"
HOME=$t XDG_CACHE_HOME=$t/cache python3 -I - "$t/cache/lutris-overlay" "$t/vd" <<'P' || fail "the virtual desktop turned off took Wine's other Explorer settings with it"
import sys
sys.path.insert(0, sys.argv[1])
import lutris.gui.application  # noqa: F401
from lutris.util.wine.prefix import WinePrefixManager
WinePrefixManager(sys.argv[2]).set_virtual_desktop(False)
text = open(sys.argv[2] + "/user.reg").read()
assert '"ShowSystray"=dword:00000000' in text and '"Desktop"' not in text, text
P
# steam_shader_cache: the Steam Lutris starts gets no NVIDIA shader folder of Lutris's (its games then compiled apart
# from Steam started any other way); other runners still get theirs
HOME=$t XDG_CACHE_HOME=$t/cache python3 -I - "$t/cache/lutris-overlay" <<'P' || fail "Lutris still points the Steam it starts at a shader folder of its own"
import sys
sys.path.insert(0, sys.argv[1])
import lutris.gui.application  # noqa: F401
from lutris.runners import import_runner
steam, linux = import_runner("steam")(), import_runner("linux")()
assert "__GL_SHADER_DISK_CACHE_PATH" not in steam.get_env(os_env=False), steam.get_env(os_env=False)
assert "__GL_SHADER_DISK_CACHE_PATH" in linux.get_env(os_env=False)
P

# dock_launching: a game launched noted for AgrOS's dock ("<its launcher entry id> <time>"; a line 3 minutes old dropped,
# a newer one kept), the code Game.launch runs, here on its own
mkdir -p "$t/run" && printf 'net.lutris.old-1 %s\nnet.lutris.new-2 %s\n' $(($(date +%s) - 200)) $(($(date +%s) - 10)) >"$t/run/agros-launching"
XDG_RUNTIME_DIR=$t/run HOME=$t XDG_CACHE_HOME=$t/cache python3 -I - "$t/cache/lutris-overlay" <<'P' || fail "a launched game not noted for the dock (dock_launching)"
import os, re, sys, textwrap, time
sys.path.insert(0, sys.argv[1])
import lutris.game  # noqa: F401  (the patched file still loads)
from lutris.util import xdgshortcuts
src = open(sys.argv[1] + "/lutris/game.py", encoding="utf-8").read()
block = re.search(r"\n( +)try:  # lutris-overlay: dock_launching\n.*?\n\1    pass\n", src, re.S)
assert block, "dock_launching not in Game.launch"
class Game:
    slug, id = "overwatch", 352
exec(textwrap.dedent(block.group(0)), {"os": os, "time": time, "xdgshortcuts": xdgshortcuts, "self": Game()})
lines = open(os.environ["XDG_RUNTIME_DIR"] + "/agros-launching").read().split("\n")
names = [l.split()[0] for l in lines if l]
assert names == ["net.lutris.new-2", "net.lutris.overwatch-352"], names
P

note=
if timeout 120 git clone -q --depth 1 https://github.com/lutris/lutris "$t/lutris-main" 2>/dev/null; then
    mkdir -p "$t/main-root" && cp -as "$t/lutris-main/lutris" "$t/main-root/lutris"
    if ! out=$(DOTS_SETTINGS=/bin/false python3 -I "$here/.local/share/lutris-overlay/patch.py" "$t/lutris-main/lutris" "$t/main-root" 2>&1); then
        ahead "the overlay doesn't build on Lutris's main: $(tail -n3 <<<"$out" | paste -sd' ')"
    else
        # (source_page_ids is plumbing: left out, a store's page loses games at random; it must keep fitting, not warn)
        ! grep -q "^WARNING: A store's own page shows all its games" <<<"$out" ||
            ahead "the store pages' fix (source_page_ids) no longer fits Lutris's main: $(grep "^WARNING: A store's own page" <<<"$out" | paste -sd' ')"
        note="on Lutris main: $(grep -c WARNING <<<"$out" || true) optional changes left out"
    fi
else
    ahead "Lutris's main couldn't be fetched: not checked"
fi
ok_line lutris-overlay "$note"
