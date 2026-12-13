#!/usr/bin/env bash
# file-roller: Archives' Flatpak where it's installed (Thunar's Extract and Compress run "file-roller" by name, through
# thunar-archive-plugin's file-roller.tap), its arguments as given; none installed said, not a silent nothing
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin"
# shellcheck disable=SC2016  # (expanded by the stand-in)
stub flatpak 'echo "flatpak $*" >>"'"$t"'/calls"; [ "$1" != info ] || [ ! -e "'"$t"'/none" ]'
# (the plugin's own script, as Thunar runs it for Extract Here, with ~/.local/bin, this, first on the PATH)
ln -s "$here/.local/bin/file-roller" "$t/bin/file-roller"
printf '#!/bin/sh\naction=$1; shift; pwd=$1; shift\nexec file-roller "--extract-to=$pwd" --extract-here --force "$@"\n' >"$t/tap"
PATH=$t/bin:$PATH sh "$t/tap" extract-here "/home/x/My Files" "/home/x/My Files/a b.zip"
[[ $(tail -1 "$t/calls") == "flatpak run org.gnome.FileRoller --extract-to=/home/x/My Files --extract-here --force /home/x/My Files/a b.zip" ]] ||
    fail "Extract Here not run in the Flatpak, its arguments as given: $(cat "$t/calls")"
# (the package's where it's still in: /usr/bin/file-roller, else said)
touch "$t/none"
if [[ ! -x /usr/bin/file-roller ]]; then
    out=$(PATH=$t/bin:$PATH file-roller x.zip 2>&1) && fail "nothing installed, yet it succeeded"
    [[ $out == *"Archives isn't installed"* ]] || fail "nothing installed not said: $out"
fi
echo "ok file-roller"
