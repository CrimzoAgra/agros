#!/usr/bin/env bash
# Caelestia's player for screen recordings (general.apps.playback, the recordings list's play button) still exists after
# the update retires the vlc and mpv packages (agros-retired: Flatpaks now): an existing account's shell.json with
# ["vlc"] (shipped 2026-12-10 to 12-13) or none (Caelestia's own default, ["mpv"]) moved to VLC's Flatpak by agros-links,
# as a new account gets it
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
for p in vlc mpv; do grep -qx "$p" "$here/packages/agros-system/agros-retired" || fail "$p no longer retired: recheck"; done
[[ $(jq -c .general.apps.playback "$here/.config/caelestia/shell.json") == '["flatpak","run","org.videolan.VLC"]' ]] ||
    fail "a new account's player changed: recheck"
h=$t/home/.config
mkdir -p "$t/lib/bin" "$t/skel/.config" "$h/caelestia" "$t/stub"
cp "$here/.local/bin/agros-links" "$here/.local/bin/json-edit" "$t/lib/bin/"
printf '#!/bin/sh\n[ "$1" = -Qq ] && exit 0\nexec /usr/bin/pacman "$@"\n' >"$t/stub/pacman"
printf '#!/bin/sh\n[ "$1" = info ] || exit 0\n[ "$2" = org.videolan.VLC ]\n' >"$t/stub/flatpak"
chmod +x "$t/stub/"*
run() {
    PATH=$t/stub:$PATH HOME=$t/home XDG_STATE_HOME=$t/home/.local/state XDG_CACHE_HOME=$t/home/.cache AGROS_PACMAN_DB=$t/pacman \
        AGROS_LIB=$t/lib AGROS_SKEL=$t/skel AGROS_SKEL_VERSIONS=$t/versions "$t/lib/bin/agros-links" >/dev/null 2>&1 || true
}
bad=()
for before in '{"general": {"apps": {"playback": ["vlc"]}}}' '{"general": {}}'; do
    rm -rf "$t/home/.local/state"; echo "$before" >"$h/caelestia/shell.json"
    run
    got=$(jq -c '.general.apps.playback // ["mpv"]' "$h/caelestia/shell.json")
    [[ $got == '["flatpak","run","org.videolan.VLC"]' ]] || bad+=("$before -> $got")
done
((${#bad[@]} == 0)) || fail "recordings play with a retired package's command: $(printf '%s; ' "${bad[@]}")"
echo "ok shell-playback"
