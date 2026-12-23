#!/usr/bin/env bash
# agros-extract: an archive opened from Files extracted beside itself, then opened in Files: one folder inside kept as it
# is (" (2)" when its name's taken), loose files in a folder named after the archive (a .tar.gz's without .tar.gz),
# a password asked for when one's needed (cancelled: nothing left behind), a broken one said and nothing left behind;
# and the default for archives (mimeapps.list), Archives still offered
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin" "$t/src/Mod/sub" "$t/loose" "$t/d"
# (opened as folders are, gio open: File Explorer)
printf '#!/bin/sh\n[ "$1" = open ] && echo "$2" >>%s/opened\n' "$t" >"$t/bin/gio"
printf '#!/bin/sh\necho "$*" >>%s/said\n' "$t" >"$t/bin/notify-send"
# (zenity: the password from $t/pw, cancelled when there's none)
printf '#!/bin/sh\n[ -f %s/pw ] && cat %s/pw || exit 1\n' "$t" "$t" >"$t/bin/zenity"
chmod +x "$t/bin"/*
echo a >"$t/src/Mod/a.ini" && echo b >"$t/src/Mod/sub/b.dds" && echo x >"$t/loose/x.txt" && echo y >"$t/loose/y.txt"
(cd "$t/src" && 7z a -bd "$t/d/one.zip" Mod >/dev/null && 7z a -bd -psecret "$t/d/locked.7z" Mod >/dev/null)
(cd "$t/loose" && 7z a -bd "$t/d/loose.zip" x.txt y.txt >/dev/null && bsdtar -czf "$t/d/pack.tar.gz" x.txt y.txt)
echo junk >"$t/d/broken.zip"
x() { rm -f "$t/opened" "$t/said"; PATH=$t/bin:$PATH "$here/.local/bin/agros-extract" "$@"; }
x "$t/d/one.zip"
[[ -f $t/d/Mod/sub/b.dds && $(cat "$t/opened") == "$t/d/Mod" ]] || fail "one folder inside: not kept as it is, opened: $(ls "$t/d")"
x "$t/d/one.zip"
[[ -f "$t/d/Mod (2)/a.ini" ]] || fail "its name taken: not beside it as \"Mod (2)\": $(ls "$t/d")"
x "$t/d/loose.zip"
[[ -f $t/d/loose/x.txt && -f $t/d/loose/y.txt && $(cat "$t/opened") == "$t/d/loose" ]] ||
    fail "loose files: not in a folder named after the archive: $(ls "$t/d")"
x "$t/d/pack.tar.gz"
[[ -f $t/d/pack/y.txt ]] || fail "a .tar.gz: not in a folder named pack: $(ls "$t/d")"
x "$t/d/locked.7z"
[[ ! -e $t/d/Mod\ \(3\) && ! -e $t/opened ]] || fail "a password cancelled: extracted or opened anyway"
echo secret >"$t/pw"
x "$t/d/locked.7z"
[[ -f "$t/d/Mod (3)/sub/b.dds" ]] || fail "the right password: not extracted: $(ls "$t/d")"
x "$t/d/broken.zip"
[[ -s $t/said && ! -e $t/opened ]] || fail "a broken archive: not said, or opened"
# (Archives' Extract: into the folder picked, its password passed; File Explorer's Extract all: not opened after)
mkdir "$t/to" && rm "$t/pw"
AGROS_EXTRACT_PASSWORD=secret x --no-open --to "$t/to" "$t/d/locked.7z"
[[ -f $t/to/Mod/a.ini && ! -e $t/opened ]] || fail "--to with a password passed, --no-open: $(ls "$t/to"), opened: $(cat "$t/opened" 2>/dev/null)"
[[ -z $(find "$t/d" -name '.agros-extract-*') ]] || fail "a folder of its own left behind: $(ls -a "$t/d")"
# Double-click: archives open with it (Archives still in Open With: its own entry names them)
e=$here/.local/share/applications/agros-extract.desktop
for type in application/zip application/vnd.rar application/x-7z-compressed application/x-compressed-tar; do
    grep -qx "$type=agros-extract.desktop;" "$here/.config/mimeapps.list" ||
        fail "$type: not agros-extract's by default"
    grep -q "^MimeType=.*$type;" "$e" || fail "$type: not in agros-extract's launcher entry"
done
grep -qx 'Exec=agros-extract %F' "$e" || fail "agros-extract's launcher entry doesn't run it"
echo "ok agros-extract"
