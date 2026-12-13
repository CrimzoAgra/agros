#!/usr/bin/env bash
# flatpak-apps on a second account of the same PC: the Flatpaks are system-wide already (the first account's run
# installed them), so each is marked done at once; the package's names in this account's dock pins, Super menu
# favourites and default apps must still become the Flatpak's, or they point at nothing once the update removes the
# package (vlc, librewolf...)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
h=$t/home sb=$t/bin lib=$t/lib
mkdir -p "$sb" "$lib" "$h/.config/quickshell/sidedock" "$h/.config/caelestia"
echo '["thunar", "vlc", "librewolf"]' >"$h/.config/quickshell/sidedock/pins.json"
echo '{"launcher": {"favouriteApps": ["vlc"]}}' >"$h/.config/caelestia/shell.json"
printf '[Default Applications]\nvideo/mp4=vlc.desktop;\n' >"$h/.config/mimeapps.list"
# (every app of the list installed system-wide already)
sed -n 's/^    "\([^|"]*\)|.*/\1/p' "$here/.local/bin/flatpak-apps" >"$t/installed"
grep -qx org.videolan.VLC "$t/installed" || fail "couldn't read flatpak-apps' list"
cat >"$sb/flatpak" <<S
#!/bin/sh
case "\$1" in
info) for a; do :; done; grep -qx "\$a" "$t/installed" ;;
list) cat "$t/installed" ;;
*) exit 0 ;;
esac
S
printf '#!/bin/sh\nexit 0\n' >"$sb/notify-send"
printf '#!/bin/sh\nexit 1\n' >"$sb/pgrep"
printf '#!/bin/sh\nexit 0\n' >"$sb/dconf"
chmod +x "$sb"/*
cp "$here/.local/bin/flatpak-apps" "$here/.local/bin/json-edit" "$lib/"
printf '#!/bin/sh\nexit 0\n' >"$lib/dots-settings"; printf '#!/bin/sh\nexit 0\n' >"$lib/game-hdr"; chmod +x "$lib"/*
HOME=$h XDG_CONFIG_HOME=$h/.config XDG_DATA_HOME=$h/.local/share XDG_STATE_HOME=$h/.local/state PATH=$sb:$PATH \
    "$lib/flatpak-apps" || true
bad=()
grep -q '"vlc"' "$h/.config/quickshell/sidedock/pins.json" && bad+=("dock pin vlc")
grep -q '"librewolf"' "$h/.config/quickshell/sidedock/pins.json" && bad+=("dock pin librewolf")
grep -q '"vlc"' "$h/.config/caelestia/shell.json" && bad+=("favourite vlc")
grep -q '=vlc.desktop;' "$h/.config/mimeapps.list" && bad+=("default app vlc.desktop")
((${#bad[@]} == 0)) || fail "the package's names left on an account whose Flatpaks were already there: ${bad[*]}"
echo "ok flatpak-rename-shared"
