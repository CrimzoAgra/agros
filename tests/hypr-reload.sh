#!/usr/bin/env bash
# hypr-reload with no XDG_RUNTIME_DIR (su, a cron job, a text login): its waiter's lock and its note in /run/user/<uid>,
# else a folder of its own in TMPDIR (0700), never a file in /tmp itself, which every account shares; one request
# waiting for the game, the next left to it (exit 3). That folder's name taken (a link, a folder anyone can write in):
# not used, nothing written through it, the reload still done once the game closes
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
uid=$(id -u)
mkdir -p "$t/hr" "$t/run" "$t/tmp" "$t/elsewhere"
cp "$here/.local/bin/hypr-reload" "$t/hr/"
# A game open until $t/closed; notifications and the reload noted
printf '#!/bin/sh\n[ ! -e "%s/closed" ]\n' "$t" >"$t/hr/game-focus"
printf '#!/bin/sh\nuntil [ -e "%s/closed" ]; do sleep 0.1; done\n' "$t" >"$t/hr/after-games"
printf '#!/bin/sh\necho "notify $*" >>"%s/ran"\n' "$t" >"$t/hr/notify-when-up"
chmod +x "$t/hr/"*
stub hyprctl "echo \"hyprctl \$*\" >>$t/ran"
# (however this ends, no waiter left behind waiting for a game in a folder gone)
on_exit "touch $t/closed; pkill -f '$t/hr/'"
reload() { ( unset XDG_RUNTIME_DIR; AGROS_RUN_USER=$t/run TMPDIR=$t/tmp PATH=$t/bin:$PATH "$t/hr/hypr-reload" "$@" ); }
waited() { for _ in $(seq 100); do grep -q "$1" "$t/ran" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
# (the first waits for the game: in the background, as dots-settings runs it)
game() {
    rm -f "$t/closed" "$t/ran"
    reload --tell &
    waiter=$!
    waited '^notify' || fail "$1: the change not said to wait for the game"
}
closed() {
    touch "$t/closed"
    wait "$waiter" || true
    [[ $(grep -c ' reload$' "$t/ran") == "$1" ]] || fail "$2: not $1 reload(s) once the game closed: $(cat "$t/ran")"
    # (its note that the change was said gone with the game: the next game's said again)
    [[ -z $(find "$t/run" "$t/tmp" -name hypr-reload-told) ]] || fail "$2: its note it was said left after the game"
}

# No /run/user/<uid>: a folder of its own in TMPDIR
game "no runtime folder"
[[ -e $t/tmp/hypr-reload-$uid/hypr-reload-pending && $(stat -c %a "$t/tmp/hypr-reload-$uid") == 700 ]] ||
    fail "no runtime folder: its lock not in a folder of its own in TMPDIR: $(ls -la "$t/tmp")"
[[ $(find "$t/tmp" -mindepth 1 -maxdepth 1) == "$t/tmp/hypr-reload-$uid" ]] || fail "a file left in TMPDIR itself"
rc=0; reload --tell || rc=$?
[[ $rc == 3 ]] || fail "no runtime folder: a second request not left to the waiting one: exit $rc"
[[ $(grep -c '^notify' "$t/ran") == 1 ]] || fail "no runtime folder: said twice: $(cat "$t/ran")"
closed 1 "no runtime folder"

# /run/user/<uid> there: in it
mkdir -m700 "$t/run/$uid"
game "/run/user"
[[ -e $t/run/$uid/hypr-reload-pending ]] || fail "its lock not in /run/user/<uid>: $(ls -la "$t/run/$uid")"
closed 1 "/run/user"
rm -rf "${t:?}/run/$uid" "$t/tmp/hypr-reload-$uid"

# Its folder's name in TMPDIR taken by a link, or by a folder anyone can write in: not used, the reload still done
ln -s "$t/elsewhere" "$t/tmp/hypr-reload-$uid"
game "a link"
[[ -z $(ls -A "$t/elsewhere") ]] || fail "written through a link in TMPDIR: $(ls -A "$t/elsewhere")"
closed 1 "a link"
rm "$t/tmp/hypr-reload-$uid"
mkdir -m777 "$t/tmp/hypr-reload-$uid" && chmod 777 "$t/tmp/hypr-reload-$uid"
game "a folder anyone can write in"
[[ -z $(ls -A "$t/tmp/hypr-reload-$uid") ]] || fail "its lock put in a folder anyone can write in"
closed 1 "a folder anyone can write in"
ok_line hypr-reload
