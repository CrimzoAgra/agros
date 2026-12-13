#!/usr/bin/env bash
# Lutris's entry for an Epic Flatpak game runs "flatpak run com.epicgames.launcher <link>" under its command prefix,
# game-hdr: that is the launcher, not a game (its games get HDR through game-hdr --epic's shim), so it's left alone as
# Steam is. Else a launcher it starts carries PROTON_ENABLE_HDR=1 (user/apps.lua tags its window hdr: its previews
# toned down, monitors.lua's SDR shader off on its screen) and MANGOHUD=1
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/home/.config/dots" "$t/sys/class/drm/card0-DP-2"
python3 -I -c 'import sys; open(sys.argv[1], "wb").write(bytes(128) + bytes([2, 3, 8, 0, 0xE3, 6, 5, 1]) + bytes(120))' \
    "$t/sys/class/drm/card0-DP-2/edid"
echo '{"games.mangohud": true}' >"$t/home/.config/dots/settings.json"
stub hyprctl 'echo "[{\"name\":\"DP-2\",\"focused\":true}]"'
stub flatpak 'env'
out=$(env -u PROTON_ENABLE_HDR -u MANGOHUD HOME="$t/home" SYSFS="$t/sys" PATH="$t/bin:$PATH" python3 "$here/.local/bin/game-hdr" \
    flatpak run com.epicgames.launcher 'com.epicgames.launcher://apps/ns%3Aitem%3AApp?action=launch&silent=true')
if grep -qE '^(PROTON_ENABLE_HDR|MANGOHUD)=' <<<"$out"; then
    fail "the Epic launcher started with $(grep -E '^(PROTON_ENABLE_HDR|MANGOHUD)=' <<<"$out" | tr '\n' ' ')"
fi
echo "ok epic-launcher-env"
