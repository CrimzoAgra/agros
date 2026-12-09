#!/usr/bin/env bash
# agros-adopt-settings: /etc/skel's files copied over an account's own, each one it replaces backed up first under the
# same path; --list names only the ones that differ (a link by where it points), files of yours AgrOS has none of left
# alone, nothing changed on a no
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
skel=$t/skel home=$t/home
mkdir -p "$skel/.config/hypr" "$skel/.local/bin" "$home/.config/hypr" "$home/.local/bin"
echo agros >"$skel/.config/hypr/hyprland.lua"; echo mine >"$home/.config/hypr/hyprland.lua"  # replaced
echo same >"$skel/.config/same"; echo same >"$home/.config/same"                             # the same: left
echo new >"$skel/.config/new"                                                                 # added
echo own >"$home/.config/own"                                                                 # yours only: left
ln -s /usr/lib/agros/bin/x "$skel/.local/bin/x"; echo script >"$home/.local/bin/x"            # a link over a file
ln -s /usr/lib/agros/bin/y "$skel/.local/bin/y"; ln -s /usr/lib/agros/bin/y "$home/.local/bin/y"  # the same link
run() { AGROS_SKEL=$skel HOME=$home bash "$here/.local/bin/agros-adopt-settings" "$@"; }
[[ $(run --list) == $'.config/hypr/hyprland.lua\n.local/bin/x' ]] || fail "--list: $(run --list)"
run <<<n >/dev/null && fail "a no went ahead"
[[ $(cat "$home/.config/hypr/hyprland.lua") == mine && ! -e $home/.config/new ]] || fail "a no changed files"
run <<<y >/dev/null || fail "a yes failed"
[[ $(cat "$home/.config/hypr/hyprland.lua") == agros && $(cat "$home/.config/new") == new ]] || fail "AgrOS's files not copied"
[[ $(readlink "$home/.local/bin/x") == /usr/lib/agros/bin/x ]] || fail "the link not put over your file"
[[ $(cat "$home/.config/own") == own ]] || fail "a file of yours alone touched"
b=$(echo "$home"/agros-settings-backup-*)
[[ -d $b && $(cat "$b/.config/hypr/hyprland.lua") == mine && $(cat "$b/.local/bin/x") == script ]] ||
    fail "the replaced files not backed up: $(find "$home" -path '*backup*' -type f)"
[[ ! -e $b/.config/same && ! -e $b/.config/own ]] || fail "files not replaced backed up anyway"
[[ $(run --list) == "None of your files would be replaced" ]] || fail "--list after: $(run --list)"
echo "ok agros-adopt-settings"
