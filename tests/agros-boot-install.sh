#!/usr/bin/env bash
# agros-boot's install script (packages/agros-boot/agros-boot.install) in a throwaway root (AGROS_ROOT), with its own
# boot-loader and boot-video-mode, agros-splash's splash-theme and boot-menu stand-ins, and the system's tools stand-ins
# (none of the machine's real ones on PATH): boot-menu run at install and noted; an upgrade runs it only when it changed (one that
# failed, or with no note: run again); removal puts GRUB's settings back from .agros-orig
# (commented out where boot-menu added them), takes boot-video-mode's video= and the quiet boot's options out (only those
# not there before AgrOS), and the motherboard's wait back. boot-loader's one decision (GRUB set up or not), and
# boot-menu's own edits of GRUB's settings, the quiet boot's kernel options (refused with one of the system's boot tools on PATH).
# The mkinitcpio drop-ins that add Plymouth's hook, and the snapshot overlay's (a booted snapshot writable in RAM), where
# they're missing; that overlay's own script
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
b=$here/packages/agros-boot
r=$t/root
export AGROS_ROOT=$r
mkdir -p "$r/usr/lib/agros/boot-video-mode" "$r/etc/default" "$r/boot" "$t/bin" "$t/sys"
ln -s "$b/boot-loader" "$r/usr/lib/agros/"
# (agros-splash's splash-theme, tested on its own: its calls noted, each run without the boot images, which
# mkinitcpio's hook makes after the transaction)
printf '#!/bin/sh\necho "splash-theme $*" >>%s/splash\n' "$t" >"$r/usr/lib/agros/splash-theme"
chmod +x "$r/usr/lib/agros/splash-theme"
# (copied: run through a link, Python looks for screenmode.py beside the file linked to)
cp "$here/system/boot-video-mode" "$here/.local/share/caelestia-greeter/screenmode.py" "$r/usr/lib/agros/boot-video-mode/"
# Only these of the system's tools (no real grub-mkconfig, mkinitcpio or efibootmgr found by command -v)
for x in bash sh env sed grep cat cp rm mkdir sha256sum python3 head tail readlink mv dirname cut ln touch chmod cmp ls tee; do
    ln -s "$(command -v "$x")" "$t/sys/$x"
done
export PATH=$t/bin:$t/sys
calls() { cat "$t/calls" 2>/dev/null; }
# Stand-ins, each noting its call: boot-menu ($BOOT_MENU_RC; $1 its version; its note written as the real one writes it),
# the boot tools; plymouth's theme in a file
menu() {
    cat >"$r/usr/lib/agros/boot-menu" <<STANDIN
#!/bin/sh
# v$1
s=$r/var/lib/agros/boot-menu.sum
mkdir -p "\${s%/*}"
echo boot-menu >>$t/calls
rc=\${BOOT_MENU_RC:-0}
if [ \$rc = 0 ]; then sha256sum <"\$0" >"\$s"; elif [ ! -f "\$s" ]; then : >"\$s"; fi
exit \$rc
STANDIN
    chmod +x "$r/usr/lib/agros/boot-menu"
}
for x in grub-mkconfig efibootmgr systemctl; do
    printf '#!/bin/sh\necho "%s $*" >>%s/calls\n' "$x" "$t" >"$t/bin/$x"
done
# (grub-mkconfig's menu as the real one makes it with agros-boot's 01_agros-trial: the boots after an update counted)
printf '[ "$1" = -o ] && echo "agros_trial" >"$2"\n' >>"$t/bin/grub-mkconfig"
# (each unit's state as systemctl says it: enabled, or $UNIT_STATE)
printf '[ "$1" = is-enabled ] && echo "${UNIT_STATE:-enabled}"\n' >>"$t/bin/systemctl"
printf '#!/bin/sh\necho "mkinitcpio $*" >>%s/calls\nexit ${MKINITCPIO_RC:-0}\n' "$t" >"$t/bin/mkinitcpio"
cat >"$t/bin/plymouth-set-default-theme" <<EOF
#!/bin/sh
case \$1 in "") cat "$t/theme" ;; -r) echo default >"$t/theme" ;; *) echo "\$1" >"$t/theme" ;; esac
EOF
printf '#!/bin/sh\necho ext4\n' >"$t/bin/findmnt"
chmod +x "$t/bin/"*
# (and checked: each boot tool these scripts run is its stand-in here, never the machine's)
for x in grub-mkconfig efibootmgr systemctl mkinitcpio findmnt; do
    [[ $(command -v "$x") == "$t/bin/$x" ]] || fail "$x isn't the stand-in: $(command -v "$x")"
done
! command -v snapper >/dev/null || fail "snapper found: $(command -v snapper)"
# shellcheck source=../packages/agros-boot/agros-boot.install
. "$b/agros-boot.install"
stamp=$r/var/lib/agros/boot-menu.sum
# (as pacman runs them: without set -e)
pac() { (set +e; "$@"); }
sum() { sha256sum <"$r/usr/lib/agros/boot-menu"; }

# boot-loader: neither GRUB's settings nor grub-mkconfig; its settings without grub-mkconfig; both (GRUB set up)
mv "$t/bin/grub-mkconfig" "$t/gm"
"$b/boot-loader" && fail "boot-loader found GRUB with none there"
echo 'GRUB_TIMEOUT=5' >"$r/etc/default/grub"
"$b/boot-loader" && fail "GRUB without grub-mkconfig taken as set up"
mv "$t/gm" "$t/bin/grub-mkconfig"
"$b/boot-loader" || fail "GRUB not found"

# Install: boot-menu run and noted (its version); failed: an empty note, run again at the next upgrade, then noted
menu 1
rm -f "$t/calls"; pac post_install >/dev/null
[[ $(cat "$t/splash") == "splash-theme --no-initramfs" ]] || fail "install: the splash not set: $(cat "$t/splash")"
[[ $(calls | head -1) == boot-menu && $(cat "$stamp") == "$(sum)" ]] || fail "install: boot-menu not run and noted: $(calls)"
rm -f "$stamp" "$t/calls"
BOOT_MENU_RC=1 pac post_install >/dev/null
[[ -f $stamp && ! -s $stamp ]] || fail "a failed boot-menu not noted as not done"
rm -f "$t/calls"; pac post_upgrade >/dev/null
[[ $(calls | grep -c boot-menu) == 1 && $(cat "$stamp") == "$(sum)" ]] || fail "a failed install's boot-menu not run again: $(calls)"
# Upgrade: the same boot-menu not run; a changed one run; one with no note run
rm -f "$t/calls" "$t/splash"; pac post_upgrade >/dev/null
grep -q boot-menu <<<"$(calls)" && fail "an unchanged boot-menu run again"
[[ $(cat "$t/splash") == "splash-theme --update --no-initramfs" ]] || fail "upgrade: the splash not made again: $(cat "$t/splash")"
menu 2
pac post_upgrade >/dev/null
[[ $(calls | grep -c boot-menu) == 1 && $(cat "$stamp") == "$(sum)" ]] || fail "a changed boot-menu not run: $(calls)"
rm -f "$stamp" "$t/calls"; menu 3
pac post_upgrade >/dev/null
[[ $(calls | grep -c boot-menu) == 1 && $(cat "$stamp") == "$(sum)" ]] || fail "boot-menu with no note not run: $(calls)"

menu 5; "$r/usr/lib/agros/boot-menu"

# Removal, GRUB: boot-menu's settings back as .agros-orig had them (one it added: commented out), "quiet" out where it
# added it, boot-video-mode's video= out, the menu made once, the motherboard's wait back, the note gone
printf '%s\n' 'GRUB_TIMEOUT_STYLE=menu' 'GRUB_TIMEOUT=5' "GRUB_CMDLINE_LINUX_DEFAULT='nowatchdog splash'" '#GRUB_DISABLE_OS_PROBER=false' \
    'GRUB_THEME="/usr/share/grub/themes/cachyos/theme.txt"' 'GRUB_DISTRIBUTOR="CachyOS"' >"$r/etc/default/grub.agros-orig"
printf '%s\n' 'GRUB_TIMEOUT_STYLE=hidden' 'GRUB_TIMEOUT=1' "GRUB_CMDLINE_LINUX_DEFAULT='nowatchdog splash video=HDMI-A-1:1920x1080@60 quiet loglevel=3 rd.udev.log_level=3 systemd.show_status=false'" \
    'GRUB_DISABLE_OS_PROBER=false' 'GRUB_THEME=/usr/share/grub/themes/agros/theme.txt' 'GRUB_DISTRIBUTOR=AgrOS' 'GRUB_DEFAULT=0' >"$r/etc/default/grub"
mkdir -p "$r/var/lib/agros" && echo 5 >"$r/var/lib/agros/efi-timeout"
# (the snapshots' submenu named AgrOS's in grub-btrfs's config, and Windows noted for the power menu)
mkdir -p "$r/etc/default/grub-btrfs" && echo '#GRUB_BTRFS_SUBMENUNAME="Arch Linux snapshots"' >"$r/etc/default/grub-btrfs/config.agros-orig"
echo 'GRUB_BTRFS_SUBMENUNAME="AgrOS snapshots"' >"$r/etc/default/grub-btrfs/config"; echo Windows >"$r/var/lib/agros/windows-entry"
rm -f "$t/calls" "$t/splash"; pac pre_remove >/dev/null
[[ $(cat "$t/splash") == "splash-theme --remove --no-initramfs" ]] || fail "removal: the splash not set back: $(cat "$t/splash")"
want=$(printf '%s\n' 'GRUB_TIMEOUT_STYLE=menu' 'GRUB_TIMEOUT=5' "GRUB_CMDLINE_LINUX_DEFAULT='nowatchdog splash'" '#GRUB_DISABLE_OS_PROBER=false' \
    'GRUB_THEME="/usr/share/grub/themes/cachyos/theme.txt"' 'GRUB_DISTRIBUTOR="CachyOS"' '#GRUB_DEFAULT=0')
[[ $(cat "$r/etc/default/grub") == "$want" ]] || fail "GRUB's settings not put back: $(cat "$r/etc/default/grub")"
[[ $(cat "$r/etc/default/grub-btrfs/config") == '#GRUB_BTRFS_SUBMENUNAME="Arch Linux snapshots"' && ! -e $r/etc/default/grub-btrfs/config.agros-orig ]] ||
    fail "the snapshots' submenu name not put back: $(cat "$r/etc/default/grub-btrfs/config")"
[[ ! -e $r/var/lib/agros/windows-entry ]] || fail "removal left the note of Windows (the power menu's button with it)"
rm -r "$r/etc/default/grub-btrfs"
[[ ! -e $r/etc/default/grub.agros-orig && ! -e $stamp && ! -e $r/var/lib/agros/efi-timeout ]] || fail "removal left its notes"
[[ $(calls | grep -c grub-mkconfig) == 1 ]] && grep -qx 'efibootmgr -q -t 5' <<<"$(calls)" || fail "removal's calls: $(calls)"

# boot-video-mode --remove: none there, exit 3; no boot loader, exit 3
rc=0; "$r/usr/lib/agros/boot-video-mode/boot-video-mode" --remove || rc=$?
((rc == 3)) || fail "boot-video-mode --remove with nothing to take out: exit $rc"
rm "$r/etc/default/grub"
rc=0; "$r/usr/lib/agros/boot-video-mode/boot-video-mode" --remove || rc=$?
((rc == 3)) || fail "boot-video-mode --remove with no boot loader: exit $rc"

# boot-menu itself on GRUB: only the lines in use set (CachyOS's commented-out #GRUB_THEME= kept as it is, not made a
# second GRUB_THEME=), the missing ones added, quiet added, GRUB's loading lines out, the menu made, the motherboard's
# wait taken away; its .agros-orig made
rm -f "$t/calls" "$r/etc/default/grub"*; rm -rf "$r/var/lib/agros"
# (neither boot loader yet: nothing done, and not noted as done, an empty note, so the next update runs it again)
rc=0; bash "$b/boot-menu" >/dev/null || rc=$?
[[ $rc == 1 && -f $r/var/lib/agros/boot-menu.sum && ! -s $r/var/lib/agros/boot-menu.sum ]] ||
    fail "boot-menu with no boot loader taken as done (rc $rc, note: $(cat "$r/var/lib/agros/boot-menu.sum" 2>/dev/null))"
rm -rf "$r/var/lib/agros"
printf '%s\n' 'GRUB_DEFAULT=saved' 'GRUB_TIMEOUT=5' "GRUB_CMDLINE_LINUX_DEFAULT='nowatchdog'" '#GRUB_THEME="/path/to/gfxtheme"' \
    'GRUB_THEME=/usr/share/grub/themes/cachyos/theme.txt' >"$r/etc/default/grub"
mkdir -p "$r/etc/grub.d" "$r/sys/firmware/efi" "$r/boot/grub" && touch "$r/boot/grub/grub.cfg"
printf '%s\n' "echo '\$message'" 'linux $path' >"$r/etc/grub.d/10_linux"
bash "$b/boot-menu" >/dev/null || fail "boot-menu on GRUB failed"
[[ $(cat "$r/var/lib/agros/boot-menu.sum") == "$(sha256sum <"$b/boot-menu")" ]] || fail "boot-menu didn't note its run"
want=$(printf '%s\n' 'GRUB_DEFAULT=0' 'GRUB_TIMEOUT=1' "GRUB_CMDLINE_LINUX_DEFAULT='nowatchdog quiet splash loglevel=3 rd.udev.log_level=3 systemd.show_status=false panic=10'" '#GRUB_THEME="/path/to/gfxtheme"' \
    'GRUB_THEME=/usr/share/grub/themes/agros/theme.txt' 'GRUB_TIMEOUT_STYLE=hidden' 'GRUB_SAVEDEFAULT=false' 'GRUB_DISABLE_OS_PROBER=false' \
    'GRUB_DISTRIBUTOR=AgrOS')
[[ $(cat "$r/etc/default/grub") == "$want" ]] || fail "boot-menu's GRUB settings: $(cat "$r/etc/default/grub")"
[[ $(cat "$r/etc/grub.d/10_linux") == 'linux $path' && -f $r/etc/default/grub.agros-orig ]] ||
    fail "GRUB's loading lines left, or no .agros-orig"
grep -qx "grub-mkconfig -o $r/boot/grub/grub.cfg.agros-new" <<<"$(calls)" && grep -qx 'efibootmgr -q -t 0' <<<"$(calls)" ||
    fail "boot-menu's GRUB calls: $(calls)"
# A settings file with no newline after its last line (an editor that leaves it off): the settings it adds on lines of
# their own, not run onto that one (GRUB_TIMEOUT=1GRUB_TIMEOUT_STYLE=hidden)
printf '%s' 'GRUB_TIMEOUT=5' >"$r/etc/default/grub"; rm -f "$r/etc/default/grub.agros-orig"
bash "$b/boot-menu" >/dev/null || fail "boot-menu on a GRUB file with no last newline failed"
grep -qx 'GRUB_TIMEOUT=1' "$r/etc/default/grub" && grep -qx 'GRUB_TIMEOUT_STYLE=hidden' "$r/etc/default/grub" ||
    fail "a setting run onto the file's last line: $(cat "$r/etc/default/grub")"
# On Btrfs with Snapper: its cleanup timer and grub-btrfsd turned on at the first run that works only (no note of one),
# not again by a later one an upgrade runs (one turned off stays off)
printf '#!/bin/sh\necho btrfs\n' >"$t/bin/findmnt"; printf '#!/bin/sh\nexit 0\n' >"$t/bin/snapper"; chmod +x "$t/bin/snapper"
rm -f "$t/calls"; bash "$b/boot-menu" >/dev/null || fail "boot-menu on Btrfs failed"
! grep -q 'systemctl enable' <<<"$(calls)" || fail "a later boot-menu turned Snapper's timer or grub-btrfsd on again: $(calls)"
rm -f "$t/calls" "$stamp"; bash "$b/boot-menu" >/dev/null || fail "boot-menu's first run on Btrfs failed"
grep -qx 'systemctl enable snapper-cleanup.timer' <<<"$(calls)" && grep -qx 'systemctl enable grub-btrfsd.service' <<<"$(calls)" ||
    fail "boot-menu's first run didn't turn on Snapper's cleanup and grub-btrfsd: $(calls)"
printf '#!/bin/sh\necho ext4\n' >"$t/bin/findmnt"; rm "$t/bin/snapper"
# The install: agros-boot's package step runs before GRUB is set up (no /boot/grub/grub.cfg, /etc/default/grub the grub
# package's own): nothing done, no .agros-orig, an empty note. The installer's own step then (after its grubcfg wrote
# CachyOS's settings) runs boot-menu: the .agros-orig is CachyOS's, the run noted. The first upgrade (boot-menu unchanged)
# leaves the boot settings alone (a change of the user's kept)
rm -rf "$r/var/lib/agros" "$r/boot/grub" "$r/etc/default/grub"*; rm -f "$t/calls"
cp "$b/boot-menu" "$r/usr/lib/agros/" && chmod 755 "$r/usr/lib/agros/boot-menu"  # (as installed)
echo 'GRUB_TIMEOUT=5  # stock' >"$r/etc/default/grub"
pac post_install >/dev/null
[[ -f $stamp && ! -s $stamp && ! -e $r/etc/default/grub.agros-orig ]] && grep -qx 'GRUB_TIMEOUT=5  # stock' "$r/etc/default/grub" ||
    fail "boot-menu acted before GRUB was set up: $(ls "$r/etc/default"), $(cat "$r/etc/default/grub")"
! grep -q 'grub-mkconfig\|efibootmgr' <<<"$(calls)" || fail "boot-menu before GRUB was set up: $(calls)"
printf '%s\n' 'GRUB_TIMEOUT=5' "GRUB_CMDLINE_LINUX_DEFAULT='nowatchdog'" 'GRUB_THEME=/usr/share/grub/themes/cachyos/theme.txt' >"$r/etc/default/grub"
cp "$r/etc/default/grub" "$t/cachyos-grub"
mkdir -p "$r/boot/grub" && touch "$r/boot/grub/grub.cfg"
"$r/usr/lib/agros/boot-menu" >/dev/null || fail "the installer's boot-menu failed"
cmp -s "$t/cachyos-grub" "$r/etc/default/grub.agros-orig" && [[ $(cat "$stamp") == "$(sum)" ]] ||
    fail "the installer's boot-menu: .agros-orig not CachyOS's, or not noted"
sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=3/' "$r/etc/default/grub"; rm -f "$t/calls"
pac post_upgrade >/dev/null
grep -qx 'GRUB_TIMEOUT=3' "$r/etc/default/grub" && ! grep -q grub-mkconfig <<<"$(calls)" ||
    fail "the first upgrade after the install ran boot-menu again: $(calls)"
# An upgrade from an agros-boot before the boots were counted (GRUB's menu without 01_agros-trial): boot-menu run again
# (the menu made again with it), and the watch turned on
# (an install from before its services' mark: none)
echo old >"$r/boot/grub/grub.cfg"; rm -f "$t/calls" "$r/var/lib/agros/boot-services-enabled"
pac post_upgrade >/dev/null
grep -qx "grub-mkconfig -o $r/boot/grub/grub.cfg.agros-new" <<<"$(calls)" && grep -qx 'systemctl enable agros-boot-trial.service' <<<"$(calls)" && grep -qx 'systemctl enable agros-shutdown-splash.service' <<<"$(calls)" ||
    fail "an upgrade to the boots counted didn't make GRUB's menu again: $(calls)"
# (made beside it and renamed over it, never written in place: the menu there, nothing left beside it)
grep -q agros_trial "$r/boot/grub/grub.cfg" && [[ ! -e $r/boot/grub/grub.cfg.agros-new ]] ||
    fail "GRUB's menu not renamed into place: $(cat "$r/boot/grub/grub.cfg"; ls "$r/boot/grub")"
# ...and turned on that once: a later upgrade leaves them as you have them (one you turned off stays off)
rm -f "$t/calls"; pac post_upgrade >/dev/null
! grep -q 'systemctl enable' <<<"$(calls)" || fail "every upgrade turned the boot check and shutdown splash on again: $(calls)"
# (one of them masked, which a single systemctl enable of both fails on whole: each enabled on its own, still marked,
# not tried at every upgrade; one not on otherwise, tried again)
rm -f "$t/calls" "$r/var/lib/agros/boot-services-enabled"; UNIT_STATE=masked pac post_upgrade >/dev/null
[[ $(grep -c '^systemctl enable [^ ]*$' "$t/calls") == 2 && -e $r/var/lib/agros/boot-services-enabled ]] || fail "a masked unit kept the boot services from being marked done"
rm -f "$r/var/lib/agros/boot-services-enabled"; UNIT_STATE=disabled pac post_upgrade >/dev/null
[[ ! -e $r/var/lib/agros/boot-services-enabled ]] || fail "the boot services marked done with one not on"
UNIT_STATE=enabled pac post_upgrade >/dev/null
rm "$r/usr/lib/agros/boot-menu"
# With AGROS_ROOT, a boot tool of the system's (here a link to one) refused before anything is done
mkdir "$t/sysbin" && ln -s "$(readlink -f "$t/sys/cat")" "$t/sysbin/efibootmgr"
cp "$r/etc/default/grub" "$t/grub-before"
out=$(PATH=$t/sysbin:$PATH bash "$b/boot-menu") && fail "boot-menu ran with the system's efibootmgr"
[[ $out == *"efibootmgr is the system's"* ]] && cmp -s "$t/grub-before" "$r/etc/default/grub" ||
    fail "boot-menu not refused before any change: $out"
# The mkinitcpio drop-in: Plymouth's hook added where missing (before an encrypt hook, else last), never twice
hooks() { bash -c 'read -ra HOOKS <<<"$1"; . "$2"; echo "${HOOKS[*]}"' _ "$1" "$b/mkinitcpio-plymouth.conf"; }
[[ $(hooks "base udev autodetect kms block filesystems fsck") == "base udev autodetect kms block filesystems fsck plymouth" ]] ||
    fail "Plymouth's hook not added last: $(hooks "base udev autodetect kms block filesystems fsck")"
[[ $(hooks "base udev block encrypt filesystems") == "base udev block plymouth encrypt filesystems" ]] ||
    fail "Plymouth's hook not before encrypt: $(hooks "base udev block encrypt filesystems")"
[[ $(hooks "base systemd plymouth sd-encrypt filesystems") == "base systemd plymouth sd-encrypt filesystems" ]] ||
    fail "Plymouth's hook added again"
# An older mkinitcpio.conf's HOOKS as a string: made an array, Plymouth's hook before encrypt
out=$(bash -c 'HOOKS="$1"; . "$2"; declare -p HOOKS' _ "base udev block encrypt filesystems" "$b/mkinitcpio-plymouth.conf")
[[ $out == 'declare -a HOOKS=([0]="base" [1]="udev" [2]="block" [3]="plymouth" [4]="encrypt" [5]="filesystems")' ]] ||
    fail "string HOOKS: $out"

# A snapshot booted from the boot menu made writable in RAM. The drop-in, on a Btrfs root: AgrOS's hook in a systemd boot
# image where none it runs is there (grub-btrfs's busybox one doesn't count there: CachyOS's installer drops it anyway),
# grub-btrfs's in a busybox one where it's installed; never twice, nor on another filesystem
# (findmnt's stand-in: $ROOT_FS, else btrfs)
# shellcheck disable=SC2016  # (expanded by the stand-ins)
printf '#!/bin/sh\necho "${ROOT_FS:-btrfs}"\n' >"$t/bin/findmnt"
# shellcheck disable=SC2016
printf '#!/bin/sh\necho "ro=${RO:-true}"\n' >"$t/bin/btrfs"
printf '#!/bin/sh\nmkdir -p %s/ram && echo %s/ram\n' "$t" "$t" >"$t/bin/mktemp"
printf '#!/bin/sh\necho "mount $*" >>%s/calls\n' "$t" >"$t/bin/mount"
chmod +x "$t/bin/findmnt" "$t/bin/btrfs" "$t/bin/mktemp" "$t/bin/mount"
snap() { bash -c 'read -ra HOOKS <<<"$1"; . "$2"; echo "${HOOKS[*]}"' _ "$1" "$b/mkinitcpio-snapshot-overlay.conf"; }
sd="base systemd autodetect microcode kms modconf block keyboard sd-vconsole plymouth filesystems"
[[ $(snap "$sd") == "$sd agros-snapshot-overlay" ]] || fail "the snapshot hook not added to a systemd image: $(snap "$sd")"
[[ $(snap "$sd grub-btrfs-overlayfs") == "$sd grub-btrfs-overlayfs agros-snapshot-overlay" ]] ||
    fail "grub-btrfs's busybox hook taken for one a systemd image runs: $(snap "$sd grub-btrfs-overlayfs")"
[[ $(snap "$sd agros-snapshot-overlay") == "$sd agros-snapshot-overlay" ]] ||
    fail "the snapshot hook added twice: $(snap "$sd agros-snapshot-overlay")"
export ROOT_FS=ext4
[[ $(snap "$sd") == "$sd" ]] || fail "the snapshot hook added on a root that isn't Btrfs: $(snap "$sd")"
unset ROOT_FS
bb="base udev autodetect block filesystems fsck"
want=$bb
[[ ! -e /usr/lib/initcpio/install/grub-btrfs-overlayfs ]] || want+=" grub-btrfs-overlayfs"
[[ $(snap "$bb") == "$want" ]] || fail "a busybox image's snapshot hook: $(snap "$bb") (grub-btrfs's, only where installed)"
[[ $(snap "$bb btrfs-overlayfs") == "$bb btrfs-overlayfs" ]] || fail "a snapshot hook added beside btrfs-overlayfs"
# (an older mkinitcpio.conf's HOOKS as a string)
[[ $(bash -c 'HOOKS="$1"; . "$2"; echo "${#HOOKS[@]}"' _ "$sd" "$b/mkinitcpio-snapshot-overlay.conf") == 12 ]] ||
    fail "string HOOKS not made an array with the snapshot hook"
# Its script, in the boot image: a read-only Btrfs root gets an overlay in RAM; a writable one, or another filesystem, not
rm -f "$t/calls"
bash "$b/snapshot-overlay" >/dev/null || fail "the snapshot overlay's script failed"
[[ $(calls) == "mount -t tmpfs snapshot-overlay $t/ram"$'\n'"mount -t overlay overlay -o lowerdir=/sysroot,upperdir=$t/ram/upper,workdir=$t/ram/work /sysroot" &&
    -d $t/ram/upper && -d $t/ram/work ]] || fail "a read-only snapshot not overlaid: $(calls)"
for env in RO=false ROOT_FS=ext4; do
    rm -f "$t/calls"
    env "$env" bash "$b/snapshot-overlay" >/dev/null || fail "the snapshot overlay's script failed ($env)"
    [[ -z $(calls) ]] || fail "overlaid with $env: $(calls)"
done
# The hook's files are the package's: the hook under the name the drop-in adds, its script and unit where it takes them
pkg=$(cat "$b/PKGBUILD")
for f in /usr/lib/initcpio/install/agros-snapshot-overlay /usr/lib/agros/snapshot-overlay /usr/lib/agros/snapshot-overlay.service; do
    grep -qF "\"\$pkgdir$f\"" <<<"$pkg" || fail "agros-boot doesn't install $f"
done
grep -qx '    add_file /usr/lib/agros/snapshot-overlay /usr/lib/agros/snapshot-overlay 755' "$b/snapshot-overlay-hook" &&
    grep -q '^    add_file /usr/lib/agros/snapshot-overlay.service /usr/lib/systemd/system/agros-snapshot-overlay.service ' "$b/snapshot-overlay-hook" &&
    grep -qx 'ExecStart=/usr/lib/agros/snapshot-overlay' "$b/snapshot-overlay.service" ||
    fail "the snapshot hook's script or unit not where it takes them from"
# The settings boot-menu sets are the ones removal puts back: a key added to one alone was never put back
set_keys=$(PATH=/usr/bin:/bin; sed -n '/for kv in GRUB_TIMEOUT_STYLE/,/; do$/p' "$here/packages/agros-boot/boot-menu" | grep -oE 'GRUB_[A-Z_]+=' | tr -d = | sort | tr '\n' ' ')
back_keys=$(PATH=/usr/bin:/bin; grep -oE 'for key in (GRUB_[A-Z_]+ ?)+' "$here/packages/agros-boot/agros-boot.install" | grep -oE 'GRUB_[A-Z_]+' | sort | tr '\n' ' ')
[[ -n $set_keys && $set_keys == "$back_keys" ]] || fail "boot-menu's settings ($set_keys) aren't the ones removal puts back ($back_keys)"
echo "ok agros-boot-install"
