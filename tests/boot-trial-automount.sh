#!/usr/bin/env bash
# boot-trial's EFI partition (esp: where GRUB's count lives) found where fstab mounts it through an automount
# (x-systemd.automount): findmnt lists the autofs placeholder and the vfat mounted on it, two lines, as auto-update's
# own /boot check knows (tail -1). Not found, the boots after an update are never armed, watched or held for
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
eval "$(sed -n '/^esp() {$/,/^}$/p' "$here/packages/agros-boot/boot-trial")"
declare -F esp >/dev/null || fail "boot-trial has no esp()"
# (findmnt's answer for an automounted ESP at /boot/efi, mounted: the placeholder, then the real one)
findmnt() { [[ " $* " == *" --mountpoint /boot/efi "* ]] && printf 'autofs\nvfat\n'; return 0; }
got=$(esp) || got=
[[ $got == /boot/efi ]] || fail "an automounted EFI partition (autofs, then vfat) not found: '$got' (boot-trial: no EFI partition, not armed)"
echo "ok boot-trial-automount"
