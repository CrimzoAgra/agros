#!/usr/bin/env bash
# A ~/.local/share/Steam that is only umu's (a real folder holding compatibilitytools.d, made by Lutris's GE-Proton
# download after Flathub's Steam had made its own folder, so flatpak-apps never links it) is not taken for the
# system's Steam: Flathub's games still listed and its sandbox still given game-hdr (else every game's launch options
# name a wrapper its sandbox doesn't have)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
flat=$t/.var/app/com.valvesoftware.Steam/.local/share/Steam
mkdir -p "$flat/steamapps" "$flat/userdata/1/config" "$t/.local/share/Steam/compatibilitytools.d/GE-Proton11-18-x86_64"
printf '"AppState"\n{\n\t"appid"\t\t"100"\n\t"name"\t\t"A Game"\n\t"StateFlags"\t\t"4"\n}\n' >"$flat/steamapps/appmanifest_100.acf"
printf '"UserLocalConfigStore"\n{\n\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n\t\t\t\t"apps"\n\t\t\t\t{\n\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n}\n' \
    >"$flat/userdata/1/config/localconfig.vdf"
out=$(HOME=$t python3 -I "$here/.local/bin/steam-installed-games")
[[ $out == '["A Game"]' ]] || fail "umu's Proton folder taken for Steam: the bar's Steam menu gets $out, not Flathub's games"
HOME=$t python3 "$here/.local/bin/game-hdr" --install >/dev/null
[[ -x $t/.var/app/com.valvesoftware.Steam/.local/bin/game-hdr ]] || fail "game-hdr not copied into Flathub's Steam's sandbox"
grep -qF "$t/.local/bin/game-hdr %command%" "$flat/userdata/1/config/localconfig.vdf" ||
    fail "Flathub's Steam's games got no launch options (HDR, MangoHud)"
echo "ok steam-installed-games-root"
