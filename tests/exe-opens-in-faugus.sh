#!/usr/bin/env bash
# A Windows program (.exe, .msi) double-clicked opens in Faugus, as the manual says, on a new account's mimeapps.list:
# with Bottles' and Protontricks' Flatpaks installed beside it (flatpak-apps) and no default named, the first app
# listed in mimeinfo.cache wins (Bottles in ~/.local/share/applications, Protontricks' launcher in Flatpak's exports)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v xdg-mime >/dev/null && command -v update-desktop-database >/dev/null || { skipped "no xdg-utils"; echo "ok exe-opens-in-faugus"; exit 0; }
flat=$t/flatpak/exports/share mine=$t/home/.local/share cfg=$t/home/.config
mkdir -p "$flat/applications" "$mine/applications" "$cfg"
entry() {  # <dir> <id> <name>
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=/usr/bin/true %%f\nMimeType=application/x-ms-dos-executable;application/x-msi;\n' \
        "$3" >"$1/$2.desktop"
}
entry "$flat/applications" com.github.Matoking.protontricks-launch "Protontricks Launcher"
entry "$flat/applications" com.usebottles.bottles Bottles
entry "$flat/applications" io.github.Faugus.faugus-launcher Faugus
# (app-names' copy of Bottles' entry, its own name: Faugus's isn't copied, it's hidden in the launcher)
entry "$mine/applications" com.usebottles.bottles Bottles
update-desktop-database -q "$flat/applications"; update-desktop-database -q "$mine/applications"
cp "$here/.config/mimeapps.list" "$cfg/mimeapps.list"
bad=()
for m in application/x-ms-dos-executable application/x-msi; do
    got=$(HOME=$t/home XDG_CONFIG_HOME=$cfg XDG_DATA_HOME=$mine XDG_DATA_DIRS=$flat XDG_CURRENT_DESKTOP='' xdg-mime query default "$m")
    [[ $got == io.github.Faugus.faugus-launcher.desktop ]] || bad+=("$m -> ${got:-none}")
done
((${#bad[@]} == 0)) || fail "a .exe double-clicked doesn't open in Faugus: $(printf '%s; ' "${bad[@]}")"
echo "ok exe-opens-in-faugus"
