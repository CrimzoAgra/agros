#!/usr/bin/env bash
# agros-system's install script (packages/agros-system/agros-system.install) and pacman.conf, in a throwaway root
# (AGROS_ROOT), its tools stand-ins: the install adds the upstream gate's and the NoExtract list's Includes after
# [options] (the ISO's copy of the list, "# agros-iso", out once the Include is in), and [agros]'s database signature
# and its mirror (a SigLevel of yours kept, a commented-out mirror line of yours counted); run again, nothing changes.
# An upgrade adds what an older AgrOS lacked, the gate's Include too (a machine from before the gate, or a pacman.conf
# whose .pacnew was merged, took Hyprland unchecked from a manual pacman -Syu). Removal takes out only what it added.
# The passwords keyring's line in passwd's PAM added once and taken out at removal. On the testing ring, its mirror
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
r=$t/root
export AGROS_ROOT=$r
mkdir -p "$r/etc/pam.d" "$t/bin"
for x in systemctl ufw; do printf '#!/bin/sh\necho "%s $*" >>%s/calls\n' "$x" "$t" >"$t/bin/$x"; done
chmod +x "$t/bin/"*
export PATH=$t/bin:$PATH
# shellcheck source=../packages/agros-system/agros-system.install
. "$here/packages/agros-system/agros-system.install"
# (as pacman runs them: without set -e)
pac() { (set +e; "$@"); }
conf=$r/etc/pacman.conf
mirror='Server = https://pub-f1a3a482900748e8b69cd81361ab96e1.r2.dev/repo/$arch'
# A new install's pacman.conf as agros-iso leaves it: the NoExtract list's ISO copy, [agros] with its first server
cachyos() {
    printf '%s\n' '[options]' 'HoldPkg = pacman glibc' 'NoExtract = usr/share/doc/* # agros-iso' 'Architecture = auto' '' \
        '[agros]' 'Server = https://crimzoagra.github.io/agros/$arch' '' '[core]' 'Include = /etc/pacman.d/mirrorlist' >"$conf"
}
want=$(printf '%s\n' '[options]' 'Include = /etc/pacman.d/agros-noextract.conf' 'Include = /etc/pacman.d/agros-gate.conf' \
    'HoldPkg = pacman glibc' 'Architecture = auto' '' '[agros]' 'SigLevel = Required DatabaseRequired' \
    'Server = https://crimzoagra.github.io/agros/$arch' "$mirror" '' '[core]' 'Include = /etc/pacman.d/mirrorlist')

# Install: both Includes, the ISO's NoExtract line gone, [agros]'s signature and mirror; again (install, upgrade): the same
cachyos
echo 'password required pam_unix.so' >"$r/etc/pam.d/passwd"
pac post_install
[[ $(cat "$conf") == "$want" ]] || fail "pacman.conf after the install: $(cat "$conf")"
grep -qx -- '-password   optional     pam_gnome_keyring.so' "$r/etc/pam.d/passwd" || fail "the keyring's line not in passwd's PAM"
pac post_install; pac post_upgrade
[[ $(cat "$conf") == "$want" ]] || fail "pacman.conf changed by a second run: $(cat "$conf")"
[[ $(grep -c pam_gnome_keyring "$r/etc/pam.d/passwd") == 1 ]] || fail "the keyring's line added twice"

# Upgrade from an AgrOS before the gate, the NoExtract list and [agros]'s mirror (or a pacman.conf.pacnew merged in):
# all of them added, the gate's Include too
printf '%s\n' '[options]' 'HoldPkg = pacman glibc' 'NoExtract = usr/share/doc/* # agros-iso' 'Architecture = auto' '' \
    '[agros]' 'Server = https://crimzoagra.github.io/agros/$arch' '' '[core]' 'Include = /etc/pacman.d/mirrorlist' >"$conf"
chmod 640 "$conf"
pac post_upgrade
# (put in place through a copy, its mode kept: written over in place, a full disk midway left it empty)
[[ $(stat -c %a "$conf") == 640 && ! -e $conf.agros-new ]] || fail "pacman.conf's mode not kept, or its copy left: $(ls -l "$r/etc")"
chmod 644 "$conf"
grep -qx 'Include = /etc/pacman.d/agros-gate.conf' "$conf" ||
    fail "an upgrade didn't add the upstream gate's Include (Hyprland not held from a manual pacman -Syu): $(cat "$conf")"
[[ $(cat "$conf") == "$want" ]] || fail "pacman.conf after an upgrade from an older AgrOS: $(cat "$conf")"
# (and Thunar's own wallpaper plugin, unpacked before the NoExtract list named it, gone: two "Set as wallpaper" else;
# Thunar's other plugins kept)
p=$r/usr/lib/thunarx-3 && mkdir -p "$p" "$r/etc/pacman.d" && touch "$p/thunar-wallpaper-plugin.so" "$p/thunar-uca.so"
cp "$here/packages/agros-system/agros-noextract.conf" "$r/etc/pacman.d/"
pac post_upgrade
[[ ! -e $p/thunar-wallpaper-plugin.so && -e $p/thunar-uca.so ]] || fail "Thunar's own wallpaper plugin left: $(ls "$p")"
rm -r "${r:?}/etc/pacman.d" "${r:?}/usr"

# Yours kept: [agros]'s own SigLevel, the mirror commented out (not added again), an Include of the gate's with a comment
printf '%s\n' '[options]' 'Include = /etc/pacman.d/agros-gate.conf  # mine' 'Architecture = auto' '' '[agros]' \
    'SigLevel = Optional' 'Server = https://crimzoagra.github.io/agros/$arch' "#$mirror" >"$conf"
cp "$conf" "$t/mine"
pac post_upgrade
[[ $(cat "$conf") == "$(sed '1a Include = /etc/pacman.d/agros-noextract.conf' "$t/mine")" ]] ||
    fail "a setting of yours changed or added again: $(cat "$conf")"

# No [agros] at all (a chroot's or CI's pacman.conf, these packages installed from files): not added by the install or
# an upgrade; the boot's repair alone puts it back (agros_repo restore: auto-update, tests/auto-update-pacman-conf.sh)
printf '%s\n' '[options]' 'Architecture = auto' >"$conf"
pac post_install; pac post_upgrade
grep -q '^\[agros\]' "$conf" && fail "[agros] added by the install where pacman.conf had none: $(cat "$conf")"

# Removal: the Includes and what it added to [agros] out, the rest as it was; passwd's PAM line out
cachyos
pac post_install
pac pre_remove; pac post_remove >/dev/null
[[ $(cat "$conf") == "$(printf '%s\n' '[options]' 'HoldPkg = pacman glibc' 'Architecture = auto' '' '[agros]' \
    'Server = https://crimzoagra.github.io/agros/$arch' '' '[core]' 'Include = /etc/pacman.d/mirrorlist')" ]] ||
    fail "pacman.conf after the removal: $(cat "$conf")"
[[ $(cat "$r/etc/pam.d/passwd") == 'password required pam_unix.so' ]] || fail "the keyring's line left in passwd's PAM"

# On the testing ring (agros-ring: Pages' line ends in $arch-testing): the mirror added is that ring's too, and taken
# out at removal
printf '%s\n' '[options]' 'Architecture = auto' '' '[agros]' 'Server = https://crimzoagra.github.io/agros/$arch-testing' >"$conf"
agros_repo
[[ $(sed -n '/^\[agros\]/,$p' "$conf") == "$(printf '%s\n' '[agros]' 'SigLevel = Required DatabaseRequired' \
    'Server = https://crimzoagra.github.io/agros/$arch-testing' "$mirror-testing")" ]] || fail "the testing ring's mirror: $(cat "$conf")"
agros_repo remove
[[ $(sed -n '/^\[agros\]/,$p' "$conf") == $'[agros]\nServer = https://crimzoagra.github.io/agros/$arch-testing' ]] ||
    fail "the testing ring's mirror not taken out at removal: $(cat "$conf")"

# Its files in /etc are backup files (one you edited kept at an upgrade, every commit being one), but for those that
# reach every machine as they are: the upstream gate, the NoExtract list, the sudoers rule (and its folder)
backup=$(cd "$here/packages/agros-system" && startdir=$PWD bash -c '. ./PKGBUILD && printf "%s\n" "${backup[@]}"')
[[ -n $backup ]] || fail "agros-system's backup= not read"
etc=$(grep -o '"$pkgdir/etc/[^"]*"' "$here/packages/agros-system/PKGBUILD" | sed 's|^"$pkgdir/||; s|"$||')
[[ -n $etc ]] || fail "agros-system's files in /etc not found in its PKGBUILD"
for f in $etc; do
    case $f in etc/pacman.d/agros-gate.conf | etc/pacman.d/agros-noextract.conf | etc/sudoers.d | etc/sudoers.d/*) continue ;; esac
    grep -qxF -- "$f" <<<"$backup" || fail "agros-system's /$f isn't a backup file: an edit of yours lost at every upgrade"
done

# The NoExtract list leaves out the pointer's other Bibata styles, never the one the desktop (hypr-vars.lua) and the
# login screen (agros-greeter) use: changed there alone, the pointer would have no theme
cursor=$(sed -n 's/^ *cursorTheme = "\([^"]*\)",$/\1/p' "$here/.config/caelestia/hypr-vars.lua")
[[ -n $cursor ]] || fail "the desktop's pointer not found in hypr-vars.lua"
grep -q "XCURSOR_THEME=$cursor " "$here/packages/agros-greeter/run" && grep -qF "Inherits=$cursor\\n" "$here/packages/agros-greeter/PKGBUILD" ||
    fail "the login screen's pointer isn't the desktop's, $cursor"
# ...nor X11 apps' (uwsm's env.d: Hyprland alone had it, and Overwatch loaded with the black default)
grep -qx "export XCURSOR_THEME=$cursor XCURSOR_SIZE" "$here/.config/uwsm/env.d/cursor.sh" ||
    fail "X11 apps' pointer (.config/uwsm/env.d/cursor.sh) isn't the desktop's, $cursor"
grep -qx "NoExtract = usr/share/icons/Bibata-\* !usr/share/icons/$cursor/\*" "$here/packages/agros-system/agros-noextract.conf" ||
    fail "the NoExtract list doesn't keep the desktop's pointer, $cursor: $(grep Bibata "$here/packages/agros-system/agros-noextract.conf")"

# The sudoers rule (papirus-folders without a password, as Caelestia calls it): sudo's own parser reads it, and its one
# command runs from / (papirus-folders takes a "Papirus" theme in the folder it's run from, which for a caller's own
# folder was root changing the caller's files). Read as sudo reads it where its tools are here (cvtsudoers)
rule=$here/system/sudoers/agros-papirus-folders
if command -v cvtsudoers >/dev/null; then
    spec=$(cvtsudoers -f json "$rule" 2>&1) || fail "sudo can't read the sudoers rule: $spec"
    [[ $(jq -c '[.User_Specs[].Cmnd_Specs[] | {c: [.Commands[].command], o: .Options}]' <<<"$spec") == \
        '[{"c":["/usr/bin/papirus-folders ^-C [a-z]+ -u$"],"o":[{"runcwd":"/"},{"authenticate":false}]}]' ]] ||
        fail "the sudoers rule isn't papirus-folders alone, without a password, run from /: $spec"
else
    grep -qx '%wheel ALL=(root) CWD=/ NOPASSWD: /usr/bin/papirus-folders ^-C \[a-z\]+ -u\$' "$rule" ||
        fail "the sudoers rule isn't papirus-folders alone, without a password, run from /: $(grep -v '^#' "$rule")"
fi

# Snapper's number cleanup as ranges, so FREE_LIMIT frees space by itself (snapper(8): heeded only with ranges): the
# installer's values (CachyOS's 50 and 15, snapper's own 10) made 2-50 and 2-15 once; a value of yours never, nor one
# set after (the note); no config yet, at the next upgrade; removal puts them back
snap=$r/etc/snapper/configs/root
rm -rf "$r/etc/snapper" "$r/var/lib/agros/snapper-ranges"
pac post_install
[[ ! -e $r/var/lib/agros/snapper-ranges ]] || fail "snapper's limits noted as done with no config to change"
mkdir -p "${snap%/*}"
printf '%s\n' 'FREE_LIMIT="0.2"' 'NUMBER_CLEANUP="yes"' 'NUMBER_LIMIT="50"' 'NUMBER_LIMIT_IMPORTANT="15"' >"$snap"
pac post_upgrade
[[ $(cat "$snap") == $'FREE_LIMIT="0.2"\nNUMBER_CLEANUP="yes"\nNUMBER_LIMIT="2-50"\nNUMBER_LIMIT_IMPORTANT="2-15"' ]] ||
    fail "snapper's installer limits not made ranges: $(cat "$snap")"
sed -i 's/^NUMBER_LIMIT=.*/NUMBER_LIMIT="50"/' "$snap"
pac post_upgrade
grep -qx 'NUMBER_LIMIT="50"' "$snap" || fail "a snapper limit set after AgrOS's changed again: $(cat "$snap")"
pac post_remove
[[ $(sed -n 's/^NUMBER_LIMIT_IMPORTANT=//p' "$snap") == '"15"' && ! -e $r/var/lib/agros/snapper-ranges ]] ||
    fail "snapper's limits not put back at removal: $(cat "$snap")"
printf '%s\n' 'NUMBER_LIMIT="20"' 'NUMBER_LIMIT_IMPORTANT="10"' >"$snap"
pac post_upgrade
[[ $(cat "$snap") == $'NUMBER_LIMIT="20"\nNUMBER_LIMIT_IMPORTANT="2-10"' ]] || fail "snapper: a limit of yours changed, or snapper's own 10 not: $(cat "$snap")"
# Windows' boot manager on the EFI partition: the hardware clock in local time (adjtime's third line), once; no Windows,
# none; set back to UTC by you after, left so
adj=$r/etc/adjtime
rm -f "$r/var/lib/agros/rtc-local"
printf '0.0 0 0.0\n0\nUTC\n' >"$adj"
pac post_upgrade
[[ $(sed -n 3p "$adj") == UTC ]] || fail "the clock put in local time with no Windows"
mkdir -p "$r/boot/efi/EFI/Microsoft/Boot" && : >"$r/boot/efi/EFI/Microsoft/Boot/bootmgfw.efi"
pac post_upgrade
[[ $(cat "$adj") == $'0.0 0 0.0\n0\nLOCAL' ]] || fail "Windows found, the clock not put in local time: $(cat "$adj")"
sed -i '3s/.*/UTC/' "$adj"
pac post_upgrade
[[ $(sed -n 3p "$adj") == UTC ]] || fail "the clock set back to UTC by you, put in local time again"
rm -f "$adj" "$r/var/lib/agros/rtc-local"
pac post_install
[[ $(cat "$adj") == $'0.0 0 0.0\n0\nLOCAL' ]] || fail "a new install beside Windows (no adjtime yet) not in local time: $(cat "$adj" 2>&1)"
# Windows on another drive (not on this EFI partition, but in the boot menu: boot-menu's note): local time too
rm -f "$r/boot/efi/EFI/Microsoft/Boot/bootmgfw.efi" "$r/var/lib/agros/rtc-local"
printf '0.0 0 0.0\n0\nUTC\n' >"$adj"
mkdir -p "$r/var/lib/agros" && echo "Windows Boot Manager (on /dev/nvme1n1p1)" >"$r/var/lib/agros/windows-entry"
pac post_upgrade
[[ $(sed -n 3p "$adj") == LOCAL ]] || fail "Windows on another drive (in the boot menu), the clock not put in local time"
rm -f "$r/var/lib/agros/windows-entry"
# UFW (on with everything coming in refused, the installer's step) letting in LocalSend's and Steam's local traffic,
# from the private networks alone, once: none without UFW; a rule you delete stays deleted; ufw failing (the
# installer's chroot), tried again; removal takes them out
rm -rf "$r/etc/ufw" "$r/var/lib/agros/ufw-lan-allowed" "$t/calls"
pac post_install
grep -q '^ufw allow' "$t/calls" 2>/dev/null && fail "ufw rules added with no UFW: $(cat "$t/calls")"
mkdir -p "$r/etc/ufw" && echo 'ENABLED=yes' >"$r/etc/ufw/ufw.conf"
printf '#!/bin/sh\necho "ufw $*" >>%s/calls\nexit 1\n' "$t" >"$t/bin/ufw"
pac post_install
[[ ! -e $r/var/lib/agros/ufw-lan-allowed ]] || fail "ufw failing, its rules noted as added"
printf '#!/bin/sh\necho "ufw $*" >>%s/calls\n' "$t" >"$t/bin/ufw"
rm -f "$t/calls"
pac post_upgrade
lan=$(grep '^ufw allow' "$t/calls" | grep -v '^ufw allow from \(10\.0\.0\.0/8\|172\.16\.0\.0/12\|192\.168\.0\.0/16\) to any port ' || true)
[[ -z $lan ]] || fail "a rule not from a private network alone: $lan"
for want in '192.168.0.0/16 to any port 53317 proto tcp comment LocalSend (AgrOS)' \
    '192.168.0.0/16 to any port 53317 proto udp comment LocalSend (AgrOS)' \
    '10.0.0.0/8 to any port 27031:27036 proto udp comment Steam (AgrOS)' \
    '172.16.0.0/12 to any port 27036:27037,27040 proto tcp comment Steam (AgrOS)'; do
    grep -qxF "ufw allow from $want" "$t/calls" || fail "not let in: $want: $(cat "$t/calls")"
done
[[ $(grep -c '^ufw allow' "$t/calls") == 12 && -e $r/var/lib/agros/ufw-lan-allowed ]] || fail "not 12 rules, once: $(cat "$t/calls")"
rm -f "$t/calls"
pac post_upgrade
grep -q '^ufw allow' "$t/calls" 2>/dev/null && fail "the rules added again (one you deleted back): $(cat "$t/calls")"
pac post_remove >/dev/null
[[ $(grep -c '^ufw delete allow from .* to any port ' "$t/calls") == 12 && ! -e $r/var/lib/agros/ufw-lan-allowed ]] ||
    fail "removal didn't take the rules out: $(cat "$t/calls" 2>&1)"
echo "ok agros-system-install"
