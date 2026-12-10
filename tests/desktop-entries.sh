#!/usr/bin/env bash
# The launcher entries in .local/share/applications: valid desktop entries (desktop-file-validate, its errors, not its
# hints), and every Exec quoted as the spec has it: an argument quoted whole ("--window-title=Phone Link"), not in part
# (--window-title="Phone Link": some launchers take the quotes as part of it)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v desktop-file-validate >/dev/null || skipped "no desktop-file-validate here: the entries not validated"
for f in "$here"/.local/share/applications/*.desktop; do
    if command -v desktop-file-validate >/dev/null; then
        out=$(desktop-file-validate "$f" 2>&1) || fail "${f##*/} isn't a valid desktop entry: $out"
        if grep -q . <<<"$(grep -v ': hint: ' <<<"$out")"; then fail "${f##*/}: $out"; fi
    fi
    while IFS= read -r exec; do
        # (each argument: a run of anything but spaces and quotes, or a quoted string; a quote inside one is wrong. Read
        # left to right: two quoted arguments with a word between, "a" b "c", aren't one quoted " b " glued to them)
        what=$(python3 -I - "$exec" <<'P'
import sys
e, i, n = sys.argv[1], 0, len(sys.argv[1])
while i < n:
    if e[i] == '"':
        if i and e[i - 1] != " ":
            print("part"); break
        j = i + 1
        while j < n and e[j] != '"':
            j += 2 if e[j] == "\\" else 1
        if j >= n:
            print("unclosed"); break
        if j + 1 < n and e[j + 1] != " ":
            print("part"); break
        i = j + 1
    else:
        i += 1
P
        )
        if [[ $what == unclosed ]]; then fail "${f##*/}: an unclosed quote in Exec=$exec"; fi
        if [[ $what == part ]]; then fail "${f##*/}: an argument quoted in part in Exec=$exec"; fi
    done < <(sed -n 's/^Exec=//p' "$f")
done
grep -qx 'Exec=scrcpy "--window-title=Phone Link" .*' "$here/.local/share/applications/phone-link.desktop" ||
    fail "Phone Link's window title not one argument"
echo "ok desktop-entries"
