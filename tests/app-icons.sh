#!/usr/bin/env bash
# app-icons: each app's icon (by its menu entry's Icon=) drawn as coloured lines into AgrOS-Lines-Dark and -Light,
# which inherit Papirus; lines, not a fill, in the icon's own colour (light on dark, dark on light); made again only
# when its file changed; removed when no app names it; an icon given as a path left alone. Run when apps change
# (app-icons.path), at login, and set by cli.json for Caelestia's command
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
for k in iconThemeDark iconThemeLight; do
    [[ $(jq -r ".theme.$k" "$here/.config/caelestia/cli.json") == "AgrOS-Lines-${k#iconTheme}" ]] ||
        fail "cli.json doesn't set the line icons for the ${k#iconTheme} scheme"
done
grep -qx 'Unit=app-icons.service' "$here/packages/agros-scripts/app-icons.path" &&
    grep -qx 'PathChanged=%h/.local/share/applications' "$here/packages/agros-scripts/app-icons.path" ||
    fail "app-icons.path doesn't run app-icons when your apps change"
share=$t/share
mkdir -p "$share/applications" "$share/icons/hicolor/scalable/apps"
# (red, with a blue square inside: its outline and the square's are lines, its colour red)
cat >"$share/icons/hicolor/scalable/apps/agros-test-app.svg" <<'S'
<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><circle cx="32" cy="32" r="28" fill="#e02020"/><rect x="22" y="22" width="20" height="20" fill="#2040e0"/></svg>
S
printf '[Desktop Entry]\nType=Application\nName=Test\nExec=true\nIcon=agros-test-app\n' >"$share/applications/test.desktop"
printf '[Desktop Entry]\nType=Application\nName=Pathed\nExec=true\nIcon=%s\n' \
    "$share/icons/hicolor/scalable/apps/agros-test-app.svg" >"$share/applications/pathed.desktop"
ic() { HOME=$t/home XDG_DATA_HOME=$t/home/.local/share XDG_DATA_DIRS=$share "$here/.local/bin/app-icons" "$@"; }
out=$(ic) || fail "app-icons failed: $out"
lines=$t/home/.local/share/icons
for th in Dark Light; do
    [[ -f $lines/AgrOS-Lines-$th/128x128/apps/agros-test-app.png ]] || fail "no $th line icon made: $(find "$lines")"
    grep -qx "Inherits=Papirus-$th,hicolor" "$lines/AgrOS-Lines-$th/index.theme" || fail "AgrOS-Lines-$th doesn't fall back on Papirus"
done
[[ $(find "$lines" -name '*.png' | wc -l) == 2 ]] || fail "an icon given as a path made too: $(find "$lines" -name '*.png')"
python3 -I - "$lines" <<'P' || fail "the line icons aren't lines in the app's colour"
import sys
from PIL import Image
for th, light in (("Dark", True), ("Light", False)):
    im = Image.open(f"{sys.argv[1]}/AgrOS-Lines-{th}/128x128/apps/agros-test-app.png").convert("RGBA")
    px = [p for p in im.getdata() if p[3] > 128]
    assert im.size == (128, 128), im.size
    # (lines: some of it drawn, far from all of it; the middle of the square, and around the circle, empty)
    assert 0.03 < len(px) / 128 ** 2 < 0.35, (th, len(px))
    assert im.getpixel((64, 64))[3] < 60 and im.getpixel((2, 2))[3] == 0, th
    # (the square's line and the circle's both there: drawn pixels near the square's edge, and near the circle's)
    assert any(im.getpixel((x, 64))[3] > 128 for x in range(40, 50)), (th, "no line at the square")
    assert any(im.getpixel((x, 64))[3] > 128 for x in range(5, 15)), (th, "no line at the circle")
    r, g, b = (sum(p[i] for p in px) / len(px) for i in range(3))
    assert r > g + 40 and r > b + 40, (th, r, g, b)
    assert (r > 180) == light, (th, "not readable on its background", r)
P
# Run again: nothing made (the same file); the file changed: made again; no app names it: gone
before=$(stat -c %Y "$lines/AgrOS-Lines-Dark/128x128/apps/agros-test-app.png")
sleep 1.1
[[ -z $(ic) ]] || fail "icons made again with nothing changed"
[[ $(stat -c %Y "$lines/AgrOS-Lines-Dark/128x128/apps/agros-test-app.png") == "$before" ]] || fail "an icon rewritten with nothing changed"
touch "$share/icons/hicolor/scalable/apps/agros-test-app.svg"
[[ $(ic) == "app-icons: 2 made" ]] || fail "an icon whose file changed not made again"
rm "$share/applications/test.desktop"; ic >/dev/null
[[ -z $(find "$lines" -name '*.png') ]] || fail "an icon no app names any more kept: $(find "$lines" -name '*.png')"
# The sheet: a picture, the themes untouched
printf '[Desktop Entry]\nType=Application\nName=Test\nExec=true\nIcon=agros-test-app\n' >"$share/applications/test.desktop"
ic --sheet "$t/sheet.png" && [[ -s $t/sheet.png && -s $t/sheet-light.png && -z $(find "$lines" -name '*.png') ]] ||
    fail "the sheet not made, or the themes written by it"
echo "ok app-icons"
