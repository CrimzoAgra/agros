#!/usr/bin/env bash
# Makes the AgrOS splash's frames (throbber-00.png ... throbber-59.png, committed beside it; run again after the
# installer's animation changes): the leaves animation the installer shows (agros-iso's LoadingLogo.qml, its path the
# first argument), its logo and name without the card, drawn by Qt Quick itself and dumped frame by frame.
# Plymouth plays a throbber's frames in 2 s whatever their number (two-step), and the shutdown splash at 30 a second
# (shutdown-splash): 60 frames, the loop as the installer's with its still hold cut to fit 2 s (the moving part as
# fast). Each frame one colour, its edges' alpha in a palette: a few KB each. Needs qt6-declarative and python-pillow
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
logo=${1:-$here/../../../../agros-iso/archiso/airootfs/usr/share/calamares/branding/agros/LoadingLogo.qml}
[[ -f $logo ]] || { echo "No LoadingLogo.qml at $logo (give its path)"; exit 1; }
qml=$(command -v qml6 || command -v qml || echo /usr/lib/qt6/bin/qml)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
# Its own copy, still (the time set per frame here, not by its animation) and with no card behind it: both checked, so
# a changed LoadingLogo.qml stops this rather than dumping something else
sed -e 's/^\( *\)running: root\.visible$/\1running: false/' -e 's/^\( *\)color: "#181920"$/\1color: "transparent"/' \
    -e 's/^\( *\)border\.width: 1$/\1border.width: 0/' "$logo" >"$t/LoadingLogo.qml"
grep -q '^ *running: false$' "$t/LoadingLogo.qml" && grep -q '^ *color: "transparent"$' "$t/LoadingLogo.qml" &&
    grep -q '^ *border\.width: 0$' "$t/LoadingLogo.qml" || { echo "LoadingLogo.qml changed: its animation or card not found"; exit 1; }
cat >"$t/dump.qml" <<'QML'
// Each frame: the time set, painted, grabbed to frame-NN.png
import QtQuick
import QtQuick.Window

Window {
    id: win

    // (the logo's box at scale 1: LoadingLogo fits its 371.78 x 100.78 into 60% x 45% of this)
    width: 620
    height: 224
    color: "transparent"
    visible: true

    LoadingLogo {
        id: logo

        anchors.fill: parent
    }

    property int frame: 0
    readonly property int frames: 60
    // The still hold cut so the loop is 2 s: (2000 - its moving part) shown whole, then the rest as it runs
    readonly property var loop: logo.loopOf(logo.leaves[0])
    readonly property real hold: 2000 - (loop.C - loop.H)

    Timer {
        id: ticker

        interval: 120
        running: true
        repeat: true
        triggeredOnStart: true
        property bool grab: false
        onTriggered: {
            const w = win;
            if (w.hold < 0) {
                console.error("the leaves' moving part is longer than 2 s");
                Qt.exit(1);
            }
            if (!ticker.grab) {
                const tau = w.frame * 2000 / w.frames;
                logo.ms = tau < w.hold ? 0 : tau - w.hold + w.loop.H;
                ticker.grab = true;
                return;
            }
            ticker.running = false;
            logo.grabToImage(r => {
                r.saveToFile("frame-" + ("0" + w.frame).slice(-2) + ".png");
                w.frame++;
                ticker.grab = false;
                if (w.frame >= w.frames)
                    Qt.quit();
                else
                    ticker.running = true;
            });
        }
    }
}
QML
(cd "$t" && QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software "$qml" dump.qml)
[[ -f $t/frame-59.png ]] || { echo "The frames weren't all made"; exit 1; }
python3 -I - "$t" "$here" <<'P'
import glob, os, sys
from PIL import Image
t, out = sys.argv[1:]
frames = [Image.open(f).convert("RGBA") for f in sorted(glob.glob(f"{t}/frame-*.png"))]
# (every frame cropped alike: the box round all of them, 2 px over, so the logo never moves)
box = None
for im in frames:
    b = im.getchannel("A").getbbox()
    if b:
        box = b if box is None else (min(box[0], b[0]), min(box[1], b[1]), max(box[2], b[2]), max(box[3], b[3]))
w, h = frames[0].size
box = (max(0, box[0] - 2), max(0, box[1] - 2), min(w, box[2] + 2), min(h, box[3] + 2))
for f in glob.glob(f"{out}/throbber-*.png"):
    os.remove(f)
# The logo's colour (LoadingLogo's line), each pixel's alpha its palette index
line = (0xbe, 0xc4, 0xee)
for i, im in enumerate(frames):
    a = im.crop(box).getchannel("A")
    p = Image.frombytes("P", a.size, a.tobytes())
    p.putpalette(list(line) * 256)
    p.save(f"{out}/throbber-{i:02d}.png", optimize=True, transparency=bytes(range(256)))
print(f"{len(frames)} frames, {box[2] - box[0]}x{box[3] - box[1]}")
P
