#!/usr/bin/env bash
# agros-adopt-settings keeps the home's own mode (a private 700 home stays 700, not /etc/skel's 755: other accounts kept
# out) and copies into a ~/.config that is a link to a folder (a dotfiles manager's), not stopping half done
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
skel=$t/skel home=$t/home
mkdir -p "$skel/.config/app" "$home"
chmod 755 "$skel"
chmod 700 "$home"
echo agros >"$skel/.config/app/conf"
run() { AGROS_SKEL=$skel HOME=$home bash "$here/.local/bin/agros-adopt-settings" "$@"; }
run --yes >/dev/null || fail "a plain adopt failed"
[[ $(stat -c %a "$home") == 700 ]] || fail "the home's mode became $(stat -c %a "$home") (was 700): other accounts can read it"
# A ~/.config that is a link to the user's own folder
home2=$t/home2
mkdir -p "$home2/dots/config"
chmod 700 "$home2"
ln -s dots/config "$home2/.config"
out=$(AGROS_SKEL=$skel HOME=$home2 bash "$here/.local/bin/agros-adopt-settings" --yes 2>&1) ||
    fail "a ~/.config that is a link stopped it: $out"
[[ $(cat "$home2/dots/config/app/conf" 2>/dev/null) == agros ]] || fail "nothing copied through the ~/.config link"
echo "ok adopt-home-mode"
