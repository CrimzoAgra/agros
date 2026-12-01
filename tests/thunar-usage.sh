#!/usr/bin/env bash
# agros-thunar-usage: its two Thunar plugins build as its PKGBUILD builds them (every symbol they use found: linked with
# -z defs) and have the three functions Thunar looks for, without which Thunar refuses to load one; Set as wallpaper
# offered for the pictures Caelestia takes only
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
pkg-config --exists thunarx-3 || { echo "skip thunar-usage (no Thunar headers)"; exit 0; }
cp "$here"/packages/agros-thunar-usage/*.c "$t/"
# shellcheck disable=SC1091  # (the PKGBUILD's build(), run where its source is)
(cd "$t" && . "$here/packages/agros-thunar-usage/PKGBUILD" && CFLAGS="-Wall -Werror" LDFLAGS='' build) >"$t/out" 2>&1 ||
    fail "doesn't build: $(tail -3 "$t/out")"
for so in agros-thunar-usage agros-thunar-wallpaper; do
    for s in thunar_extension_initialize thunar_extension_shutdown thunar_extension_list_types; do
        grep -qw "$s" <<<"$(nm -D --defined-only "$t/$so.so")" || fail "$so: $s not exported"
    done
done
# (Caelestia's list: caelestia/utils/wallpaper.py's is_valid_image)
r=$(python3 -I -c '
import ctypes, sys
f = ctypes.CDLL(sys.argv[1]).agros_wallpaper_takes
f.argtypes = [ctypes.c_char_p]
for p in sys.argv[2:]:
    print(p, f(p.encode()))
' "$t/agros-thunar-wallpaper.so" /a/b.png /a/B.JPG /a/c.jpeg /a/d.webp /a/e.tif /a/f.tiff /a/g.gif /a/h.svg /a/i.bmp \
    /a/png /a.png/j /a/k.png.txt)
want=$'/a/b.png 1\n/a/B.JPG 1\n/a/c.jpeg 1\n/a/d.webp 1\n/a/e.tif 1\n/a/f.tiff 1\n/a/g.gif 1\n/a/h.svg 0\n/a/i.bmp 0\n/a/png 0\n/a.png/j 0\n/a/k.png.txt 0'
[[ $r == "$want" ]] || fail "Set as wallpaper offered for the wrong files: $r"
# The usage bar's words (a size and what it is; GLib's size has a no-break space before the unit), and where the used
# and free ones go: centred under their parts, kept inside the bar's ends and apart (a nearly full drive)
r=$(LC_ALL=C python3 -I -c '
import ctypes, sys
lib = ctypes.CDLL(sys.argv[1])
lib.agros_usage_label.argtypes, lib.agros_usage_label.restype = [ctypes.c_uint64, ctypes.c_char_p], ctypes.c_char_p
print(lib.agros_usage_label(120 * 10**9, b"used").decode())
d = ctypes.c_double
lib.agros_usage_place.argtypes = [d, d, d, d, d, d, ctypes.POINTER(d), ctypes.POINTER(d)]
for split, end in ((250, 1000), (980, 1000), (5, 1000), (290, 300)):
    u, f = d(), d()
    lib.agros_usage_place(0, split, end, 100, 100, 12, ctypes.byref(u), ctypes.byref(f))
    print(split, round(u.value), round(f.value))
' "$t/agros-thunar-usage.so")
# (the last a short bar nearly full: the two pushed apart, 12 px between them, the free ones at the end)
want=$'120.0\u00a0GB used\n250 75 575\n980 440 900\n5 0 452\n290 88 200'
[[ $r == "$want" ]] || fail "the usage bar's words or their places: $r"
# Thunar's text without the free space at its end (only there: a file named like it kept); a language whose words
# start with the size (none before it): as it is
r=$(python3 -I -c '
import ctypes, sys
f = ctypes.CDLL(sys.argv[1]).agros_usage_trim
f.argtypes, f.restype = [ctypes.c_char_p, ctypes.c_char_p], ctypes.c_char_p
for text, words in (("8 files: 10.3 MiB  |  Free space: 374.9 GB", "Free space: "),
                    ("\"Free space: x\" selected  |  Free space: 1 GB", "Free space: "),
                    ("Selection: 2 files: 3 MiB", "Free space: "), ("8 files  |  1 GB free", "")):
    print(f(text.encode(), words.encode()).decode())
' "$t/agros-thunar-usage.so")
want=$'8 files: 10.3 MiB\n"Free space: x" selected\nSelection: 2 files: 3 MiB\n8 files  |  1 GB free'
[[ $r == "$want" ]] || fail "Thunar's text not without its free space: $r"
grep -q 'g_file_has_uri_scheme(loc, "trash")' "$here/packages/agros-thunar-usage/thunar-usage.c" ||
    fail "no usage bar in the trash (the home drive's)"
echo "ok thunar-usage"
