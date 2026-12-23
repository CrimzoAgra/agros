#!/usr/bin/env bash
# Caelestia's player for screen recordings (general.apps.playback, the recordings list's play button) still exists after
# the update retires the vlc and mpv packages (agros-retired) and VLC's Flatpak (flatpak-apps: Media Player, agros-apps,
# in its place): an existing account's shell.json with ["vlc"] (shipped 2026-12-10 to 12-13), VLC's Flatpak (12-13 to
# 12-22) or none (Caelestia's own default, ["mpv"]) moved to AgrOS's Media Player by agros-links, as a new account gets
# it; one you picked kept
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
for p in vlc mpv; do grep -qx "$p" "$here/packages/agros-system/agros-retired" || fail "$p no longer retired: recheck"; done
[[ $(jq -c .general.apps.playback "$here/.config/caelestia/shell.json") == '["agros-media-player"]' ]] ||
    fail "a new account's player changed: recheck"
h=$t/home/.config
mkdir -p "$t/lib/bin" "$t/skel/.config" "$h/caelestia" "$t/stub"
cp "$here/.local/bin/agros-links" "$here/.local/bin/json-edit" "$t/lib/bin/"
printf '#!/bin/sh\n[ "$1" = -Qq ] && exit 0\nexec /usr/bin/pacman "$@"\n' >"$t/stub/pacman"
chmod +x "$t/stub/"*
run() {
    PATH=$t/stub:$PATH HOME=$t/home XDG_STATE_HOME=$t/home/.local/state XDG_CACHE_HOME=$t/home/.cache AGROS_PACMAN_DB=$t/pacman \
        AGROS_LIB=$t/lib AGROS_SKEL=$t/skel AGROS_SKEL_VERSIONS=$t/versions "$t/lib/bin/agros-links" >/dev/null 2>&1 || true
}
# Media Player not installed yet: VLC kept
echo '{"general": {"apps": {"playback": ["vlc"]}}}' >"$h/caelestia/shell.json"; run
[[ $(jq -c .general.apps.playback "$h/caelestia/shell.json") == '["vlc"]' ]] || fail "VLC replaced before Media Player is installed"
mkdir -p "$t/home/.local/share/applications"; touch "$t/home/.local/share/applications/org.agros.MediaPlayer.desktop"
bad=()
for before in '{"general": {"apps": {"playback": ["vlc"]}}}' '{"general": {"apps": {"playback": ["flatpak", "run", "org.videolan.VLC"]}}}' \
    '{"general": {}}' '{"general": {"apps": {"playback": ["celluloid"]}}}'; do
    rm -rf "$t/home/.local/state"; echo "$before" >"$h/caelestia/shell.json"
    run
    got=$(jq -c '.general.apps.playback // ["mpv"]' "$h/caelestia/shell.json")
    want='["agros-media-player"]'
    [[ $before == *celluloid* ]] && want='["celluloid"]'
    [[ $got == "$want" ]] || bad+=("$before -> $got")
done
((${#bad[@]} == 0)) || fail "recordings play with a retired package's command: $(printf '%s; ' "${bad[@]}")"
echo "ok shell-playback"
