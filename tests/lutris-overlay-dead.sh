#!/usr/bin/env bash
# Every Lutris overlay change that steps aside without a word when its text isn't there (reap_children, flathub_steam)
# still changes the installed Lutris: one that changes nothing on it is dead code, a fix Lutris made itself, kept and
# maintained for nothing, and never said as left out (vulkaninfo_once, egs_refresh and bnet_not_installed went so,
# Lutris 0.5.23 doing them itself)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
src=$(python3 -Ic 'import sysconfig; print(sysconfig.get_path("purelib"))')/lutris
[[ -d $src ]] || { skipped "Lutris not installed"; echo "ok lutris-overlay-dead"; exit 0; }
mkdir -p "$t/root/bin"
cp -as "$src" "$t/root/lutris"
out=$(DOTS_SETTINGS=/bin/false python3 -I "$here/.local/share/lutris-overlay/patch.py" "$src" "$t/root" 2>&1) ||
    fail "the overlay doesn't build on the installed Lutris: $(tail -n3 <<<"$out")"
dead=()
# <change> <file> <text the change puts there>
while read -r change file mark; do
    grep -qF -- "$mark" "$t/root/lutris/$file" 2>/dev/null || dead+=("$change ($file)")
done <<'L'
reap_children util/system.py lutris-overlay: no zombie
flathub_steam util/steam/config.py lutris-overlay: flathub_steam
L
((${#dead[@]} == 0)) || fail "changes that change nothing on the installed Lutris $(pacman -Q lutris 2>/dev/null | cut -d' ' -f2): ${dead[*]}"
echo "ok lutris-overlay-dead"
