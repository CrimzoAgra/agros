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
    # (its subkinds too, [syntax.duplicate-ids]: two items with one id, which doesn't load)
    out=$("$lint" "$@" 2>&1 | grep -A2 -E '\[syntax(\.[a-z-]+)?\]' || true)
    [[ -z $out ]] || fail "doesn't parse: ${out//"$t"\//}"
}

files=()
for f in "$here"/.config/quickshell/*/*.qml "$here"/.local/share/caelestia-overlay/*.qml \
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
echo "ok qml-parse"
