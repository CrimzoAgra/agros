#!/usr/bin/env bash
# lutris-library and an open Lutris (a stand-in with the library-refresh action, on a session bus of the test's own):
# told to refresh when the run changed the library, not when it changed nothing (lutris-library.path starts it on every
# read Lutris makes: a refresh each time reset the view, and its reads started the next run)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v dbus-run-session >/dev/null || { echo "skip lutris-library-refresh (no dbus-run-session)"; exit 0; }
# (GIO_USE_VFS=local: no gvfs started on the test's bus, which outlived it and said "A connection to the bus can't be
# made" after the test's own last line)
export HOME=$t XDG_DATA_HOME=$t/.local/share XDG_CACHE_HOME=$t/.cache XDG_CONFIG_HOME=$t/.config T=$t HERE=$here GIO_USE_VFS=local
mkdir -p "$t/.local/share/lutris" "$t/.cache/lutris" "$t/.config/lutris"
cat >"$t/lutris.py" <<'P'
import sys
from gi.repository import Gio
app = Gio.Application(application_id="net.lutris.Lutris")
action = Gio.SimpleAction.new("library-refresh", None)
action.connect("activate", lambda *_: open(sys.argv[1] + "/refreshed", "a").write("x\n"))
app.add_action(action)
app.connect("activate", lambda *_: open(sys.argv[1] + "/ready", "w").close())
app.hold()
app.run([])
P
cat >"$t/test" <<'S'
set -euo pipefail
python3 -I "$T/lutris.py" "$T" & trap "kill $!" EXIT
for _ in $(seq 100); do [[ -e $T/ready ]] && break; sleep 0.1; done
[[ -e $T/ready ]] || { echo "FAIL: the stand-in Lutris did not start"; exit 1; }
refreshes() { cat "$T/refreshed" 2>/dev/null | wc -l; }
fail() { echo "FAIL: $1 ($(tr '\n' ';' <<<"$out"))"; exit 1; }
run() { out=$(python3 -I "$HERE/.local/bin/lutris-library" 2>&1) || fail "lutris-library failed"; }
run   # a new database: the launchers listed
[[ $(refreshes) == 1 ]] || fail "the run that listed the launchers refreshed Lutris $(refreshes) times (want 1)"
run   # nothing new
[[ $(refreshes) == 1 ]] || fail "a run that changed nothing refreshed Lutris"
python3 -Ic 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("INSERT INTO service_games (service, appid, name, slug) VALUES (?, ?, ?, ?)", ("gog", "1", "Game", "game")); c.commit()' \
    "$T/.local/share/lutris/pga.db"
run   # a store game added
[[ $(refreshes) == 2 ]] || fail "a run that added a game did not refresh Lutris"
# Lutris's sidebar, as a refresh updates it, deletes the categories with no games (the empty .hidden each run makes):
# that write starts the next run, which must not count the category it makes again as a change (a refresh every 22 s)
python3 -Ic 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("DELETE FROM categories WHERE id NOT IN (SELECT category_id FROM games_categories)"); c.commit()' \
    "$T/.local/share/lutris/pga.db"
run   # Lutris's clean-up seen
[[ $(refreshes) == 2 ]] || fail "a run after Lutris dropped the empty categories refreshed Lutris again"
# ...and with nothing to hide, no Hidden category made at all (Lutris's clean-up of an empty one wrote the database,
# which started another run); one made once a copy goes into it (the same game on a second store)
hidden() { python3 -Ic 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); r = c.execute("SELECT id FROM categories WHERE name = ?", (".hidden",)).fetchone(); print(c.execute("SELECT COUNT(*) FROM games_categories WHERE category_id = ?", (r[0],)).fetchone()[0] if r else "none")' \
    "$T/.local/share/lutris/pga.db"; }
[[ $(hidden) == none ]] || fail "an empty Hidden category made ($(hidden) games in it)"
python3 -Ic 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("INSERT INTO service_games (service, appid, name, slug) VALUES (?, ?, ?, ?)", ("steam", "2", "Game", "game")); c.commit()' \
    "$T/.local/share/lutris/pga.db"
run   # the same game on Steam: the GOG copy hidden
[[ $(hidden) == 1 ]] || fail "a second copy of a game not hidden (Hidden: $(hidden))"
echo "ok lutris-library-refresh"
S
dbus-run-session -- bash "$t/test"
