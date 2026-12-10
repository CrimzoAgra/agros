#!/usr/bin/env bash
# The owner's own setup never ships to every new account: agros-hyprland-settings' package() (its PKGBUILD's, run as
# makepkg would, on a copy of the repo's .config and a made-up Caelestia) leaves one machine's files out of /etc/skel:
# the owner's screens (caelestia/user/hosts/<hostname>.lua: nothing naming those hostnames) and Legion Control's
# saved profile (lenovo-profile-*.bin). The repo keeps them, for dotfiles-sync
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
g() { git -C "$1" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "${@:2}"; }
d=$t/src/caelestia-dots
mkdir -p "$d/hypr/hyprland"
for c in fish foot fastfetch micro thunar uwsm spicetify; do mkdir -p "$d/$c"; echo "$c" >"$d/$c/conf"; done
echo 'x = 1' >"$d/starship.toml"
printf '%s\n' '    hl.exec_cmd("caelestia shell -d")' >"$d/hypr/hyprland/execs.lua"
git init -q "$d" && g "$d" add -A && g "$d" commit -qm one
a=$t/repo
mkdir -p "$a/packages/agros-hyprland-settings" "$a/.local/share"
cp "$here/packages/agros-hyprland-settings/PKGBUILD" "$a/packages/agros-hyprland-settings/"
cp -R "$here/.config" "$a/"
for s in applications firefox lutris fonts icons; do cp -R "$here/.local/share/$s" "$a/.local/share/"; done
git init -q "$a" && g "$a" add -A && g "$a" commit -qm one
# The owner's machines: the hosts the repo has screens for, and the two it had when this was written
hosts=(LegionCachy TerraCachy)
for f in "$here"/.config/caelestia/user/hosts/*.lua; do [[ -f $f ]] && { n=${f##*/}; hosts+=("${n%.lua}"); }; done
# shellcheck disable=SC1091,SC2034  # (the PKGBUILD's package(), with makepkg's variables, as makepkg runs it: -e, no -u)
(set +u; cd "$a/packages/agros-hyprland-settings" && startdir=$PWD srcdir=$t/src pkgdir=$t/pkg &&
    . ./PKGBUILD && package) >"$t/out" 2>&1 || fail "package() failed: $(tail -3 "$t/out")"
skel=$t/pkg/etc/skel
[[ -d $skel/.config/caelestia/user ]] || fail "test setup: no Caelestia user settings in /etc/skel"
for h in "${hosts[@]}"; do
    found=$(cd "$skel" && { find . -name "*$h*"; grep -rl -- "$h" . || true; })
    [[ -z $found ]] || fail "the owner's machine $h in /etc/skel: $found"
done
found=$(cd "$skel" && find . -path '*/caelestia/user/hosts/*' -o -name 'lenovo-profile-*')
[[ -z $found ]] || fail "one machine's own files in /etc/skel: $found"
echo "ok skel-owner"
