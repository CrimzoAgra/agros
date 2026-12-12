#!/usr/bin/env bash
# app-icons: each app's icon (by its menu entry's Icon=) drawn into AgrOS-Themed as a rounded tile in the scheme's
# primary container, the icon on it in two tones of the scheme (its dark parts darker than the tile, its light parts
# lighter), inheriting Papirus of the scheme's mode; made again only when its file or the colours changed; removed when
# no app names it; an icon given as a path left alone; state.json (the shell loads the icons by it) changes with them.
# Run when apps change (app-icons.path), at login and after each scheme change (amoled-apps), set by cli.json
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
for k in iconThemeDark iconThemeLight; do
    [[ $(jq -r ".theme.$k" "$here/.config/caelestia/cli.json") == AgrOS-Themed ]] || fail "cli.json doesn't set the themed icons ($k)"
done
grep -qx 'Unit=app-icons.service' "$here/packages/agros-scripts/app-icons.path" &&
    grep -qx 'PathChanged=%h/.local/share/applications' "$here/packages/agros-scripts/app-icons.path" ||
    fail "app-icons.path doesn't run app-icons when your apps change"
grep -q 'iconSource(' "$here/.config/quickshell/switcher/shell.qml" && grep -q 'iconSource(' "$here/.local/share/caelestia-overlay/Dock.qml" &&
    grep -q 'AgrOS-Themed/state.json' "$here/.config/quickshell/common/WindowApps.qml" ||
    fail "the dock or the switcher doesn't load the themed icons by their state.json"
share=$t/share state=$t/home/.local/state
mkdir -p "$share/applications" "$share/icons/hicolor/scalable/apps" "$state/caelestia"
# (black with a white square inside: its dark part one tone, the square the other)
cat >"$share/icons/hicolor/scalable/apps/agros-test-app.svg" <<'S'
<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><circle cx="32" cy="32" r="30" fill="#101010"/><rect x="20" y="20" width="24" height="24" fill="#f0f0f0"/></svg>
S
printf '[Desktop Entry]\nType=Application\nName=Test\nExec=true\nIcon=agros-test-app\n' >"$share/applications/test.desktop"
printf '[Desktop Entry]\nType=Application\nName=Pathed\nExec=true\nIcon=%s\n' \
    "$share/icons/hicolor/scalable/apps/agros-test-app.svg" >"$share/applications/pathed.desktop"
scheme() { printf '{"mode": "%s", "colours": {"primary": "%s", "primaryContainer": "%s", "onPrimaryContainer": "%s"}}' "$@" >"$state/caelestia/scheme.json"; }
scheme dark b4c5ff 404880 dde1ff
ic() { HOME=$t/home XDG_DATA_HOME=$t/home/.local/share XDG_STATE_HOME=$state XDG_DATA_DIRS=$share "$here/.local/bin/app-icons" "$@"; }
out=$(ic) || fail "app-icons failed: $out"
th=$t/home/.local/share/icons/AgrOS-Themed png=$th/128x128/apps/agros-test-app.png
[[ -f $png ]] || fail "no themed icon made: $(find "$t/home")"
grep -qx "Inherits=Papirus-Dark,hicolor" "$th/index.theme" || fail "AgrOS-Themed doesn't fall back on Papirus-Dark"
[[ $(find "$th" -name '*.png' | wc -l) == 1 ]] || fail "an icon given as a path made too: $(find "$th" -name '*.png')"
[[ $(jq -r '.icons["agros-test-app"]' "$th/state.json") == true && $(jq -r .dir "$th/state.json") == "$th/128x128/apps" ]] ||
    fail "state.json doesn't list the icon: $(cat "$th/state.json")"
look() {
    python3 -I - "$png" "$@" <<'P' || fail "the themed icon isn't the tile and two tones ($*)"
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGBA")
tile, dark, light = (tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) for h in sys.argv[2:5])
near = lambda p, c: all(abs(a - b) < 24 for a, b in zip(p[:3], c))
assert im.size == (128, 128), im.size
assert im.getpixel((1, 1))[3] == 0, "a corner not cut round"
assert near(im.getpixel((14, 64)), tile), ("the tile", im.getpixel((14, 64)), tile)
assert near(im.getpixel((64, 64)), light), ("the icon's light part", im.getpixel((64, 64)), light)
assert near(im.getpixel((64, 30)), dark), ("the icon's dark part", im.getpixel((64, 30)), dark)
P
}
# (dark: the tile the container, the dark part the container at 45%, the light part on-container)
look 404880 1d2039 dde1ff
# Run again: nothing made (same file, same colours); new colours, or the file changed: made again, state.json too
before=$(stat -c %Y "$png") v=$(jq -r .version "$th/state.json")
sleep 1.1
[[ -z $(ic) && $(stat -c %Y "$png") == "$before" ]] || fail "an icon redrawn with nothing changed"
scheme light 4a5c92 dde1ff 001849
[[ $(ic) == "app-icons: 1 made" ]] || fail "the icon not redrawn in new colours"
[[ $(jq -r .version "$th/state.json") != "$v" ]] || fail "state.json's version unchanged after a redraw"
grep -qx "Inherits=Papirus-Light,hicolor" "$th/index.theme" || fail "the light scheme's theme doesn't fall back on Papirus-Light"
# (light: the dark part on-container, the light part the container most of the way to white)
look dde1ff 001849 f7f8ff
touch "$share/icons/hicolor/scalable/apps/agros-test-app.svg"
[[ $(ic) == "app-icons: 1 made" ]] || fail "an icon whose file changed not made again"
rm "$share/applications/test.desktop"; ic >/dev/null
[[ -z $(find "$th" -name '*.png') && $(jq -c .icons "$th/state.json") == '{}' ]] || fail "an icon no app names any more kept"
# The sheet: a picture, the theme untouched
printf '[Desktop Entry]\nType=Application\nName=Test\nExec=true\nIcon=agros-test-app\n' >"$share/applications/test.desktop"
ic --sheet "$t/sheet.png" && [[ -s $t/sheet.png && -z $(find "$th" -name '*.png') ]] || fail "the sheet not made, or the theme written by it"
echo "ok app-icons"
