#!/usr/bin/env bash
# Dual-booting: Windows reached from the power menu, not only with Esc in the boot menu's 1 s. boot-menu (in a
# throwaway root, the boot tools stand-ins) notes os-prober's Windows entry for everyone to read (the menu is root's
# alone), and takes the note away when there's none; it names the entries and the snapshots' submenu AgrOS, not
# CachyOS. windows-reboot sets the next boot only: the firmware's Windows Boot Manager (efibootmgr -n), else GRUB's
# entry (grub-reboot) only off Btrfs (GRUB can't clear a one-time choice there: every boot after went to Windows).
# The power menu's button, from the overlay on the installed Caelestia, shows on that note and runs the unit polkit
# lets a user at the machine start
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
b=$here/packages/agros-boot
r=$t/root
export AGROS_ROOT=$r
mkdir -p "$r/usr/lib/agros/boot-video-mode" "$r/etc/default/grub-btrfs" "$r/etc/grub.d" "$r/boot/grub" "$r/sys/firmware/efi" "$t/bin" "$t/sys"
ln -s "$b/boot-loader" "$r/usr/lib/agros/"
printf '#!/bin/sh\nexit 3\n' >"$r/usr/lib/agros/boot-video-mode/boot-video-mode"; chmod +x "$r/usr/lib/agros/boot-video-mode/boot-video-mode"
for x in bash sh env sed grep cat cp rm mkdir sha256sum head tail readlink mv dirname cut ln touch chmod tee stat; do
    ln -s "$(command -v "$x")" "$t/sys/$x"
done
export PATH=$t/bin:$t/sys
# (grub-mkconfig's menu: $t/menu as it is, os-prober's entries in it or not)
printf '#!/bin/sh\n[ "$1" = -o ] && cat %q >"$2"\nexit 0\n' "$t/menu" >"$t/bin/grub-mkconfig"
for x in efibootmgr systemctl grub-reboot; do printf '#!/bin/sh\necho "%s $*" >>%q\n' "$x" "$t/calls" >"$t/bin/$x"; done
printf '#!/bin/sh\ncat %q 2>/dev/null || echo ext4\n' "$t/fs" >"$t/bin/findmnt"
chmod +x "$t/bin/"*
printf '%s\n' "GRUB_DISTRIBUTOR='CachyOS'" 'GRUB_TIMEOUT=5' >"$r/etc/default/grub"
printf '%s\n' 'GRUB_BTRFS_LIMIT="50"' '#GRUB_BTRFS_SUBMENUNAME="Arch Linux snapshots"' >"$r/etc/default/grub-btrfs/config"
touch "$r/boot/grub/grub.cfg" "$r/etc/grub.d/10_linux"
win="Windows Boot Manager (on /dev/nvme0n1p1)"
printf '%s\n' "menuentry 'AgrOS' --class agros --class os {" '}' \
    "menuentry '$win' --class windows --class os \$menuentry_id_option 'osprober-efi-1234' {" '}' >"$t/menu"
bash "$b/boot-menu" >/dev/null || fail "boot-menu failed"
note=$r/var/lib/agros/windows-entry
[[ $(cat "$note" 2>/dev/null) == "$win" ]] || fail "Windows in the menu not noted: $(cat "$note" 2>/dev/null)"
[[ $(stat -c %a "$note") == 644 ]] || fail "the note of Windows not readable by everyone: $(stat -c %a "$note")"
grep -qx 'GRUB_DISTRIBUTOR=AgrOS' "$r/etc/default/grub" || fail "the boot entries not named AgrOS: $(cat "$r/etc/default/grub")"
grep -qx 'GRUB_BTRFS_SUBMENUNAME="AgrOS snapshots"' "$r/etc/default/grub-btrfs/config" &&
    [[ -f $r/etc/default/grub-btrfs/config.agros-orig ]] || fail "the snapshots' submenu not named AgrOS's: $(cat "$r/etc/default/grub-btrfs/config")"
# Windows gone from the menu: the note too
printf '%s\n' "menuentry 'AgrOS' --class agros --class os {" '}' >"$t/menu"
bash "$b/boot-menu" >/dev/null || fail "boot-menu failed"
[[ ! -e $note ]] || fail "the note of Windows left with no Windows in the menu"

# windows-reboot: no note, nothing set
w=$b/windows-reboot
rm -f "$t/calls"
bash "$w" >/dev/null && fail "windows-reboot with no Windows in the menu set something"
[[ ! -s $t/calls ]] || fail "windows-reboot with no Windows: $(cat "$t/calls")"
mkdir -p "${note%/*}" && echo "$win" >"$note"
# UEFI with Windows Boot Manager: the firmware's next boot
printf '#!/bin/sh\n[ $# = 0 ] && printf "BootCurrent: 0001\\nBoot0001* AgrOS\\tHD(1)\\nBoot0003* Windows Boot Manager\\tHD(2)\\n" && exit 0\necho "efibootmgr $*" >>%q\n' "$t/calls" >"$t/bin/efibootmgr"
rm -f "$t/calls"; echo btrfs >"$t/fs"
bash "$w" >/dev/null || fail "windows-reboot with Windows Boot Manager failed"
[[ $(cat "$t/calls") == "efibootmgr -q -n 0003" ]] || fail "Windows Boot Manager not the next boot: $(cat "$t/calls")"
# None in the firmware, /boot/grub on Btrfs: refused, nothing set
printf '#!/bin/sh\n[ $# = 0 ] && printf "Boot0001* AgrOS\\tHD(1)\\n" && exit 0\necho "efibootmgr $*" >>%q\n' "$t/calls" >"$t/bin/efibootmgr"
rm -f "$t/calls"
bash "$w" >/dev/null && fail "windows-reboot used grub-reboot on Btrfs (never cleared: Windows at every boot after)"
grep -q 'grub-reboot\|-n' "$t/calls" && fail "windows-reboot on Btrfs set: $(cat "$t/calls")"
# ...off Btrfs (BIOS): GRUB's entry, once
rm -r "$r/sys/firmware/efi"; echo ext4 >"$t/fs"; rm -f "$t/calls"
bash "$w" >/dev/null || fail "windows-reboot off Btrfs failed"
[[ $(cat "$t/calls") == "grub-reboot $win" ]] || fail "GRUB's Windows entry not the next boot: $(cat "$t/calls")"
# The unit runs it, and polkit lets an active local user start that unit (only start, only it)
grep -qx 'ExecStart=/usr/lib/agros/windows-reboot' "$b/agros-windows-reboot.service" || fail "the unit doesn't run windows-reboot"
rules=$b/agros-windows-reboot.rules
grep -q 'action.lookup("unit") == "agros-windows-reboot.service"' "$rules" && grep -q 'action.lookup("verb") == "start"' "$rules" &&
    grep -q 'subject.local && subject.active' "$rules" || fail "polkit's rule isn't for starting the unit, by a user at the machine"

# The power menu (the overlay on the installed Caelestia): the button on the note, the next boot set, then the restart
[[ -d /etc/xdg/quickshell/caelestia ]] || { echo "ok boot-windows (power menu SKIPPED: Caelestia not installed)"; exit 0; }
export PATH=$t/.py:/usr/local/bin:/usr/bin:/bin
unset AGROS_ROOT
h=$t/home; mkdir -p "$h/.local/share" "$t/qbin"
printf '#!/bin/sh\necho "{}"\n' >"$t/qbin/dots-settings"; printf '#!/bin/sh\nexit 0\n' >"$t/qbin/notify-send"; chmod +x "$t/qbin"/*
cp -R "$here/.local/share/caelestia-overlay" "$h/.local/share/"
out=$(HOME=$h XDG_STATE_HOME=$h/state PATH=$t/qbin:$PATH DOTS_SETTINGS=$t/qbin/dots-settings "$here/.local/bin/caelestia-overlay" 2>&1) ||
    fail "the overlay failed: $(tail -3 <<<"$out")"
m=$h/.config/quickshell/caelestia/modules/session/Content.qml
grep -q 'path: "/var/lib/agros/windows-entry"' "$m" && grep -q 'visible: root.windowsEntry !== ""' "$m" ||
    fail "the power menu's Windows button not shown by the note: $(grep -n windows "$m")"
grep -qF 'systemctl start agros-windows-reboot.service && exec systemctl reboot' "$m" || fail "the Windows button doesn't set the next boot, then restart"
grep -q 'KeyNavigation.down: windows.visible ? windows : shutdown' "$m" || fail "the arrows skip the Windows button"
echo "ok boot-windows"
