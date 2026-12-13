#!/usr/bin/env bash
# json-edit's lock, checked so it can fail: a writer holding <file>.lock reads the file, waits, then writes its change;
# json-edit run meanwhile must wait for it, or the writer's stale copy loses json-edit's change. (caelestia-pin.sh's
# check of the same lock reads only after its wait, so it passes with the lock taken out too)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
# race <json-edit>: the place written while a pin's change is under way; both kept or not
race() {
    local f=$t/shell.json
    echo '{"launcher": {"favouriteApps": ["foot"]}}' >"$f"
    rm -f "$t/read"
    # shellcheck disable=SC2016  # (expanded by that sh)
    flock "$f.lock" sh -c 'jq ".launcher.favouriteApps += [\"thunar\"]" "$1" >"$1.new"; touch "$2"; sleep 0.6; mv "$1.new" "$1"' \
        _ "$f" "$t/read" &
    local holder=$!
    for _ in {1..50}; do [[ -e $t/read ]] && break; sleep 0.05; done
    # shellcheck disable=SC2016  # (jq's own variable)
    "$1" "$f" --indent 4 --arg l Lisbon '.services.weatherLocation = $l'
    wait "$holder"
    [[ $(jq -c '[.launcher.favouriteApps, .services.weatherLocation]' "$f") == '[["foot","thunar"],"Lisbon"]' ]]
}
race "$here/.local/bin/json-edit" || fail "json-edit's change lost to a writer holding the lock: $(cat "$t/shell.json")"
# (the check itself: json-edit with its lock taken out fails it)
sed 's/^    flock 9$/    :/' "$here/.local/bin/json-edit" >"$t/json-edit-nolock" && chmod +x "$t/json-edit-nolock"
! cmp -s "$here/.local/bin/json-edit" "$t/json-edit-nolock" || fail "json-edit's flock line not found: recheck this test"
! race "$t/json-edit-nolock" || fail "this check passes without the lock too"
echo "ok json-edit-lock"
