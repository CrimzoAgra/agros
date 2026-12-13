#!/usr/bin/env bash
# game-hdr --install: Lutris's command prefix (HDR, MangoHud in Lutris's games) where Lutris reads its system settings.
# Lutris's config folder is ~/.config/lutris whenever that exists (lutris/settings.py: only without it is it
# ~/.local/share/lutris; update-kinds reads it by that rule too). A home from an older Lutris has ~/.config/lutris with no
# system.yml in it: the prefix went to ~/.local/share/lutris/system.yml, which Lutris never reads
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
home=$t/home
mkdir -p "$home/.config/lutris/games" "$home/.local/share/lutris"
: >"$home/.config/lutris/lutris.conf"
HOME=$home python3 "$here/.local/bin/game-hdr" --install >/dev/null
[[ -f $home/.config/lutris/system.yml ]] && grep -qF "prefix_command: $home/.local/bin/game-hdr" "$home/.config/lutris/system.yml" ||
    fail "the prefix not where Lutris reads it (~/.config/lutris/system.yml); written to: $(ls "$home"/.local/share/lutris/system.yml 2>/dev/null)"
echo "ok game-hdr-lutris-config"
