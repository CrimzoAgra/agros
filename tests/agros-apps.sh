#!/usr/bin/env bash
# agros-apps (AgrOS's Rust apps): shipped by agros-desktop, built in CI with what it needs, every app's binary and menu
# entry installed, and the GNOME app each replaces no longer installed as a Flatpak. (Its Rust tests run in the
# PKGBUILD's check(), as CI builds it.)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
p=$here/packages/agros-apps
grep -qE '^\s+agros-apps\b' "$here/packages/agros-desktop/PKGBUILD" || fail "agros-desktop doesn't bring agros-apps"
# (its lines continued with \ read as one)
ci=$(sed -e ':a' -e '/\\$/{N;s/\\\n//;ba' -e '}' "$here/ci/build-repo.sh")
for d in rust gtk4 libqalculate libsoup3 libshumate gstreamer gst-plugins-good; do
    grep -qE "pacman -S [^#]*\b$d\b" <<<"$ci" || fail "CI doesn't install $d to build agros-apps"
done
grep -q '^check()' "$p/PKGBUILD" || fail "agros-apps' Rust tests not run as it's built"
[[ -s $p/Cargo.lock ]] || fail "no Cargo.lock: the build (--frozen) can't pin the crates"
# (each app: its crate folder, the binary its crate builds, the menu entry, the Flatpak it replaces, - for none)
apps=(
    "calculator agros-calculator org.agros.Calculator org.gnome.Calculator"
    "weather agros-weather org.agros.Weather org.gnome.Weather"
    "clocks agros-clocks org.agros.Clocks org.gnome.clocks"
    "logs agros-logs org.agros.Logs org.gnome.Logs"
    "text-editor agros-text-editor org.agros.TextEditor org.gnome.TextEditor"
    "archives agros-archives org.agros.Archives org.gnome.FileRoller"
    "scanner agros-scanner org.agros.Scanner org.gnome.SimpleScan"
    "camera agros-camera org.agros.Camera org.gnome.Snapshot"
    "maps agros-maps org.agros.Maps org.gnome.Maps"
    "disks agros-disks org.agros.Disks org.gnome.DiskUtility"
    "files agros-files org.agros.Files -"
    "media-player agros-media-player org.agros.MediaPlayer org.videolan.VLC"
    "photos agros-photos org.agros.Photos org.gnome.gThumb"
)
for app in "${apps[@]}"; do
    read -r dir bin entry replaces <<<"$app"
    grep -qx "name = \"$bin\"" "$p/$dir/Cargo.toml" || fail "$dir doesn't build $bin"
    grep -qE "^members = .*\"$dir\"" "$p/Cargo.toml" || fail "$dir not in the workspace"
    grep -q "target/release/$bin\" \"\$pkgdir/usr/bin/$bin\"" "$p/PKGBUILD" || fail "$bin not installed"
    grep -q "$dir/$entry.desktop\"" "$p/PKGBUILD" || fail "$entry.desktop not installed"
    grep -qE "^Exec=$bin( %[FU])?$" "$p/$dir/$entry.desktop" || fail "$entry.desktop doesn't start $bin"
    grep -q "APP_ID: &str = \"$entry\"" "$p/$dir/src/main.rs" || fail "$bin's app id isn't its menu entry's name (no icon in the dock)"
    ! command -v desktop-file-validate >/dev/null || out=$(desktop-file-validate "$p/$dir/$entry.desktop" 2>&1) ||
        fail "$entry.desktop: $out"
    [[ $replaces != - ]] && grep -q "\"$replaces|" "$here/.local/bin/flatpak-apps" && fail "flatpak-apps still installs $replaces ($bin replaces it)"
done
# Maps' "your location": geoclue lets it ask without the demo agent's question (its desktop id, as locate.rs gives it)
[[ $(grep -A1 -x '\[org.agros.Maps\]' "$here/system/geoclue/agros.conf") == *$'\nallowed=true' ]] || fail "geoclue doesn't let Maps ask"
grep -q '"org.agros.Maps".to_variant()' "$p/maps/src/locate.rs" || fail "Maps doesn't tell geoclue its desktop id"
# File Explorer, Thunar's replacement: apps' "Show in folder" (org.freedesktop.FileManager1) started over D-Bus and
# owned by the app; Thunar, its archive plugin and AgrOS's Thunar plugins out of agros-desktop and retired
svc=$p/files/org.agros.Files.FileManager1.service
grep -qx 'Name=org.freedesktop.FileManager1' "$svc" && grep -qx 'Exec=/usr/bin/agros-files --gapplication-service' "$svc" ||
    fail "File Explorer's D-Bus service isn't FileManager1's, started as agros-files --gapplication-service"
grep -q 'usr/share/dbus-1/services/org.agros.Files.FileManager1.service"' "$p/PKGBUILD" || fail "FileManager1's service not installed"
grep -q '"org.freedesktop.FileManager1"' "$p/files/src/main.rs" || fail "File Explorer doesn't own org.freedesktop.FileManager1"
for pkg in thunar thunar-archive-plugin agros-thunar-usage; do
    grep -qE "^\s+[^#]*\b$pkg\b" "$here/packages/agros-desktop/PKGBUILD" && fail "agros-desktop still brings $pkg"
    grep -qx "$pkg" "$here/packages/agros-system/agros-retired" || fail "$pkg not retired (left on machines from before)"
done
# Media Player and Photos, VLC's and gThumb's replacements: the Flatpaks flatpak-apps installed taken away (as GNOME's
# apps were), and each the default for its files; Media Player's controls the shell's (MPRIS, its menu entry named)
replaced=$(sed -n '/^replaced_flatpaks()/,/^}/p' "$here/.local/bin/flatpak-apps")
for id in org.videolan.VLC org.gnome.gThumb; do
    [[ $replaced == *"$id"* ]] || fail "flatpak-apps doesn't take $id away"
done
grep -qx 'video/mp4=org.agros.MediaPlayer.desktop;' "$here/.config/mimeapps.list" &&
    grep -qx 'audio/mpeg=org.agros.MediaPlayer.desktop;' "$here/.config/mimeapps.list" &&
    grep -qx 'image/jpeg=org.agros.Photos.desktop;' "$here/.config/mimeapps.list" || fail "videos, music or pictures don't open in AgrOS's apps"
grep -q '"org.mpris.MediaPlayer2.agros-media-player"' "$p/media-player/src/mpris.rs" &&
    grep -q '"DesktopEntry" => "org.agros.MediaPlayer"' "$p/media-player/src/mpris.rs" || fail "Media Player isn't on MPRIS as itself"
echo "ok agros-apps"
