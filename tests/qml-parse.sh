#!/usr/bin/env bash
# Every QML file parses (Qt's qmllint, syntax errors only, duplicate ids among them: the imports of Quickshell and
# Caelestia it can't resolve here aren't errors): the separate shells (each ~/.config/quickshell/*/shell.qml) and what
# they share (common/), the login screen, the overlay's own components, the Settings app's reader of Caelestia's
# options, and Caelestia's files as the overlay patches them (a patch that fits its anchors can still leave broken QML,
# which only shows as a shell that doesn't start)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
lint=$(command -v /usr/lib/qt6/bin/qmllint qmllint6 2>/dev/null | head -1) || true
[[ -n $lint ]] || { echo "skip qml-parse (no Qt 6 qmllint)"; exit 0; }
# syntax <file>...: all in one qmllint (one a file was ~150 runs), each error's message names its file
syntax() {
    local out
    # (its subkinds too, [syntax.duplicate-ids]: two items with one id, which doesn't load; and a property bound twice)
    out=$("$lint" "$@" 2>&1 | grep -A2 -E '\[(syntax(\.[a-z-]+)?|duplicate-property-binding)\]' || true)
    [[ -z $out ]] || fail "doesn't parse: ${out//"$t"\//}"
}

files=()
for f in "$here"/.config/quickshell/*/*.qml "$here"/.local/share/caelestia-overlay/*.qml "$here"/.local/share/caelestia-overlay/drawers/*.qml \
    "$here"/.local/share/caelestia-greeter/shell.qml "$here"/.local/share/dots-settings/*.qml; do
    [[ ${f##*/} == *-block.qml ]] && continue  # (fragments patch.py puts in Caelestia's files: checked there, below)
    files+=("$f")
done
syntax "${files[@]}"

[[ -d /etc/xdg/quickshell/caelestia ]] || { echo "ok qml-parse (SKIPPED: Caelestia not installed, its patched files not checked)"; exit 0; }
# Every feature on, whatever your Settings app says
printf '#!/bin/sh\necho "{}"\n' >"$t/dots-settings"; chmod +x "$t/dots-settings"
cp -as /etc/xdg/quickshell/caelestia "$t/caelestia"
DOTS_SETTINGS=$t/dots-settings python3 "$here/.local/share/caelestia-overlay/patch.py" /etc/xdg/quickshell/caelestia "$t/caelestia" >/dev/null ||
    true  # (a patch that no longer fits is tests/caelestia-overlay.sh's to report)
mapfile -t files < <(find "$t/caelestia" -type f -name '*.qml')
((${#files[@]} > 10)) || fail "only ${#files[@]} patched QML files: the overlay didn't run"
syntax "${files[@]}"
# ...and no name bound twice in one object, a signal handler too (qmllint says so for a property alone): two
# Component.onCompleted in Nexus.qml, one Caelestia's and one a patch's, and the shell didn't start
python3 -I - "$t/caelestia" "${files[@]}" <<'PY' || fail "a name bound twice in one object (the shell doesn't load it)"
import re, sys
root, bad = sys.argv[1], []
for path in sys.argv[2:]:
    sets, n = [set()], 0
    for n, line in enumerate(open(path, encoding="utf-8"), 1):
        code = re.sub(r'"(\\.|[^"\\])*"|\'(\\.|[^\'\\])*\'|//.*', "", line)
        m = re.match(r"\s*([A-Za-z_][\w.]*)\s*:(?!:)", code)
        if m and not code.lstrip().startswith(("case ", "default")):
            if m.group(1) in sets[-1]:
                bad.append(f"{path[len(root) + 1:]}:{n}: {m.group(1)}")
            sets[-1].add(m.group(1))
        for ch in code:
            if ch == "{":
                sets.append(set())
            elif ch == "}" and len(sets) > 1:
                sets.pop()
print("\n".join(bad), file=sys.stderr)
sys.exit(1 if bad else 0)
PY
echo "ok qml-parse"
