#!/usr/bin/env bash
# Browsers and video apps drawn whole (apps.lua): their window classes, native and Flatpak, matched by the rule's pattern as Hyprland
# matches it (the whole class); other apps, and a browser's web apps (their own class), not
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
line=$(grep -m1 'class = "^(librewolf|' "$here/.config/caelestia/user/apps.lua") || fail "the browsers' rule not found in apps.lua"
grep -q 'opaque = true, force_rgbx = true, tag = "+dots_opaque"' <<<"$(grep -A1 -F "$line" "$here/.config/caelestia/user/apps.lua")" ||
    fail "the browsers' rule doesn't make them opaque, their own alpha ignored (with window peek's tag)"
grep -qx 'hl.window_rule({ match = { class = "^\[Tt\]hunar\$" }, force_rgbx = true })' "$here/.config/caelestia/user/apps.lua" ||
    fail "Thunar's own alpha not ignored (the wallpaper through it)"
re=$(sed -E 's/.*class = "([^"]*)".*/\1/; s/\\\\/\\/g' <<<"$line")
for c in librewolf io.gitlab.librewolf-community firefox firefox-esr org.mozilla.firefox zen app.zen_browser.zen chromium \
    Chromium-browser org.chromium.Chromium google-chrome com.google.Chrome brave-browser com.brave.Browser vivaldi-stable \
    microsoft-edge floorp mullvadbrowser Google-chrome Brave-browser Vivaldi-stable Microsoft-edge Opera com-nuvio-app-MainKt \
    com.nuvio.media.desktop Chromium Helium; do
    grep -qxE "$re" <<<"$c" || fail "a browser not drawn whole: $c"
done
for c in codium foot org.gnome.Nautilus firefoxpwa chrome-youtube-Default librewolf-test iogitlabXlibrewolf-community; do
    ! grep -qxE "$re" <<<"$c" || fail "not a browser, drawn whole: $c"
done
echo "ok browser-opaque"
