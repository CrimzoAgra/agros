#!/usr/bin/env bash
# flatpak-apps' steam_move: the system's Steam folder (games, login, settings) moved into Flathub's Steam's. Flathub's
# Steam is installed mid-run, and the other Flatpaks after it take minutes (Epic, Faugus, Bottles...): opened meanwhile
# (the dock's Steam: steam-start picks Flathub's as soon as it's installed), it made a fresh folder of its own, and from
# then on the move is skipped for good ("only where it has none yet"), without a word and with exit 0: the games,
# login and settings stay behind in ~/.local/share/Steam, which Flathub's Steam never reads. Either the library reaches
# Flathub's Steam, or the run says it didn't (exit 1: tried again, the failure said)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
h=$t/home sb=$t/bin
mkdir -p "$sb" "$h/.local/state/agros"
# (every app done, only Steam's Flatpak installed: the run goes straight to its after-steps, steam_move among them)
sed -n 's/^    "\([A-Za-z0-9_.-]*\)|.*/\1/p' "$here/.local/bin/flatpak-apps" >"$h/.local/state/agros/flatpak-apps"
grep -qx com.valvesoftware.Steam "$h/.local/state/agros/flatpak-apps" || fail "flatpak-apps' list not read"
cat >"$sb/flatpak" <<'S'
#!/bin/sh
case "$1" in
info) for a; do [ "$a" = com.valvesoftware.Steam ] && exit 0; done; exit 1 ;;
list) exit 0 ;;
*) exit 0 ;;
esac
S
printf '#!/bin/sh\nexit 1\n' >"$sb/pgrep"  # (Steam closed)
printf '#!/bin/sh\nexit 0\n' >"$sb/notify-send"
chmod +x "$sb"/*
# The system's Steam's folder, with a game; Flathub's own, made by its first start while the other apps installed
mkdir -p "$h/.local/share/Steam/steamapps" "$h/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps"
echo game >"$h/.local/share/Steam/steamapps/appmanifest_100.acf"
rc=0
HOME=$h PATH=$sb:$PATH bash "$here/.local/bin/flatpak-apps" >/dev/null 2>&1 || rc=$?
[[ -e $h/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/appmanifest_100.acf ]] || ((rc != 0)) ||
    fail "the system's Steam library left behind, Flathub's Steam without it, and nothing said (exit 0)"
echo "ok flatpak-apps-steam-race"
