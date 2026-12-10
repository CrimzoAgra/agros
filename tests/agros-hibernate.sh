#!/usr/bin/env bash
# agros-hibernate in a throwaway root (AGROS_ROOT), every system tool a stand-in (none of the machine's on PATH): enable
# makes the @swap subvolume (marked AgrOS's), its fstab lines, a swap file the size of the memory below zram's priority,
# GRUB's resume drop-in and the boot images' (made again only for a busybox one, whose HOOKS then get resume before
# filesystems); again: already on; disable takes all of it out (fstab as it was). Refused, nothing changed: no battery
# (a mouse's doesn't count), not an administrator, not Btrfs, a snapshot booted, no GRUB, too little space, a locked-down
# kernel, a swap of your own; a step that fails undoes the ones before; a subvolume of yours never deleted; a rollback's
# leftover subvolume reused by enable and deleted by disable; a swap file still in use left as it is
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
s=$here/.local/bin/agros-hibernate
r=$t/root
mkdir -p "$t/sys"
for x in bash sh env sed grep cat cp rm mkdir awk stat readlink mv chmod mktemp rmdir tail ln touch truncate od tr cmp; do
    ln -s "$(command -v "$x")" "$t/sys/$x"
done
calls() { cat "$t/calls" 2>/dev/null; }
note() { printf 'echo "%s $*" >>%s/calls' "$1" "$t"; }
stub btrfs "$(note btrfs)
case \$1/\$2 in
    subvolume/create) mkdir \"\$3\" ;;
    subvolume/delete) rm -rf \"\$3\" ;;
    filesystem/mkswapfile) [ \"\${MKSWAP_RC:-0}\" = 0 ] || exit 1; truncate -s \"\${4%G}G\" \"\$7\" ;;
    inspect-internal/map-swapfile) echo 1234567 ;;
esac"
# (the top, subvolid=5: a link to $t/top; /swap: a link to its @swap)
stub mount "$(note mount)
if [ \"\$1\" = -t ]; then rmdir \"\$6\" && ln -s $t/top \"\$6\"; else rmdir \"\$1\" && ln -s $t/top/@swap \"\$1\" && touch $t/swap-mounted; fi"
stub umount "$(note umount)
[ -L \"\$1\" ] && rm \"\$1\" && mkdir \"\$1\"; [ \"\$1\" != $r/swap ] || rm -f $t/swap-mounted"
stub swapon "$(note swapon)
echo \"/swap/swapfile file 8388604 0 \$2\" >>$r/proc/swaps"
stub swapoff "$(note swapoff)
[ \"\${SWAPOFF_RC:-0}\" = 0 ] || exit 1; grep -v '^/swap/swapfile' $r/proc/swaps >$t/swaps.new; mv $t/swaps.new $r/proc/swaps"
stub grub-mkconfig "$(note grub-mkconfig)
[ \"\$1\" = -o ] && cat $r/etc/default/grub.d/*.cfg >\"\$2\" 2>/dev/null; true"
stub mkinitcpio "$(note mkinitcpio)"
stub findmnt 'case "$*" in
    "-no FSTYPE /") echo "${FS:-btrfs}" ;;
    "-no SOURCE /") echo "/dev/sda2[/@]" ;;
    "-no UUID /") echo uuid-1 ;;
    *--mountpoint\ /swap*) [ -e '"$t"'/swap-mounted ] ;;
esac'
stub df 'echo Avail; echo $((${FREE_GIB:-50} * 1024 * 1024 * 1024))'
stub systemctl ':'
stub id 'echo "${GROUPS_OF:-agros wheel}"'
stub sudo "$(note sudo)"
export PATH=$t/bin:$t/sys AGROS_ROOT=$r
for x in btrfs mount grub-mkconfig mkinitcpio findmnt swapon sudo; do
    [[ $(command -v "$x") == "$t/bin/$x" ]] || fail "$x isn't the stand-in: $(command -v "$x")"
done

fresh() {
    rm -rf "$r" "$t/top" "$t/calls" "$t/swap-mounted"
    mkdir -p "$r/proc" "$r/run" "$r/etc" "$r/boot/grub" "$r/usr/lib/agros" "$r/sys/power" "$r/sys/class/power_supply/BAT0" "$t/top/@"
    printf 'MemTotal:        8120316 kB\n' >"$r/proc/meminfo"
    printf 'Filename\tType\tSize\tUsed\tPriority\n/dev/zram0 partition 8120316 0 100\n' >"$r/proc/swaps"
    printf 'UUID=uuid-1 / btrfs subvol=/@,noatime 0 0\nUUID=EF /boot/efi vfat umask=0077 0 2\n' >"$r/etc/fstab"
    cp "$r/etc/fstab" "$t/fstab.orig"
    echo 'HOOKS=(base systemd autodetect microcode modconf block keyboard sd-vconsole plymouth filesystems)' >"$r/etc/mkinitcpio.conf"
    echo Battery >"$r/sys/class/power_supply/BAT0/type"
    echo 'freeze mem disk' >"$r/sys/power/state"
    printf '#!/bin/sh\nexit ${GRUB_RC:-0}\n' >"$r/usr/lib/agros/boot-loader" && chmod +x "$r/usr/lib/agros/boot-loader"
}
run() { rc=0; out=$("$s" "$@" </dev/null 2>&1) || rc=$?; }
unchanged() {
    cmp -s "$r/etc/fstab" "$t/fstab.orig" || fail "$1: fstab changed"
    [[ ! -e $t/top/@swap && ! -e $r/etc/default/grub.d && ! -e $r/etc/mkinitcpio.conf.d ]] || fail "$1: something made"
    [[ -z $(calls) ]] || fail "$1: tools run: $(calls)"
    [[ $out == *"Nothing was changed."* ]] || fail "$1: not said: $out"
    ((rc == 1)) || fail "$1: exit $rc"
}

# Battery: the PC's; a mouse's (scope Device) isn't
fresh
"$s" battery || fail "a laptop's battery not found"
mkdir -p "$r/sys/class/power_supply/hidpp_battery_0"
echo Battery >"$r/sys/class/power_supply/hidpp_battery_0/type" && echo Device >"$r/sys/class/power_supply/hidpp_battery_0/scope"
rm -r "$r/sys/class/power_supply/BAT0"
! "$s" battery || fail "a mouse's battery counted as the PC's"
run enable
unchanged "no battery"
[[ $out == *"No battery"* ]] || fail "no battery: not said: $out"

# Not an administrator: refused, sudo never asked; an administrator: run again through sudo
fresh
AGROS_EUID=1000 GROUPS_OF="agros users" run enable
unchanged "not an administrator"
[[ $out == *"Only an administrator"* ]] || fail "not an administrator: not said: $out"
AGROS_EUID=1000 run enable
[[ $(calls) == "sudo "*/agros-hibernate" enable" ]] || fail "an administrator's run not through sudo: $(calls)"
rm -f "$t/calls"

# Each refusal: nothing changed
fresh; FS=ext4 run enable; unchanged "not btrfs"; [[ $out == *"isn't on Btrfs (ext4)"* ]] || fail "not btrfs: $out"
fresh; FS=overlay run enable; unchanged "a snapshot booted"; [[ $out == *snapshot* ]] || fail "a snapshot booted: $out"
fresh; GRUB_RC=1 run enable; unchanged "no GRUB"; [[ $out == *"No GRUB"* ]] || fail "no GRUB: $out"
fresh; FREE_GIB=12 run enable; unchanged "too little space"
[[ $out == *"needs 8 GiB"*"12 GiB is free"* ]] || fail "too little space: not said: $out"
fresh; mkdir -p "$r/sys/kernel/security"; echo 'none [integrity] confidentiality' >"$r/sys/kernel/security/lockdown"
run enable; unchanged "locked down"; [[ $out == *"locked down"* ]] || fail "locked down: $out"
fresh; echo 'freeze mem' >"$r/sys/power/state"; run enable; unchanged "no disk state"
fresh; echo '/dev/sda3 partition 4194300 0 -2' >>"$r/proc/swaps"; run enable; unchanged "a swap partition in use"
[[ $out == *"swap of its own"* ]] || fail "a swap partition: not said: $out"
fresh; echo 'UUID=x none swap defaults 0 0' >>"$r/etc/fstab"; cp "$r/etc/fstab" "$t/fstab.orig"; run enable
unchanged "a swap partition in fstab"

# Enable: all of it, zram still first
fresh
run enable
((rc == 0)) || fail "enable failed ($rc): $out"
[[ -f $t/top/@swap/.agros-hibernate ]] || fail "the subvolume isn't marked AgrOS's"
[[ $(stat -c %s "$t/top/@swap/swapfile") == $((8 * 1024 * 1024 * 1024)) ]] || fail "the swap file isn't the memory's size (8 GiB)"
grep -qx 'UUID=uuid-1 /swap btrfs subvol=/@swap,noatime 0 0' "$r/etc/fstab" || fail "no /swap mount in fstab: $(cat "$r/etc/fstab")"
grep -qx '/swap/swapfile none swap defaults,pri=10 0 0' "$r/etc/fstab" || fail "no swap file in fstab: $(cat "$r/etc/fstab")"
grep -q '^/swap/swapfile file .* 10$' "$r/proc/swaps" || fail "the swap file not in use at priority 10: $(cat "$r/proc/swaps")"
grep -qx 'GRUB_CMDLINE_LINUX="${GRUB_CMDLINE_LINUX} resume=UUID=uuid-1 resume_offset=1234567"' "$r/etc/default/grub.d/90-agros-hibernate.cfg" ||
    fail "GRUB's resume drop-in wrong: $(cat "$r/etc/default/grub.d/90-agros-hibernate.cfg")"
grep -q 'resume_offset=1234567' "$r/boot/grub/grub.cfg" || fail "GRUB's menu not made with it"
[[ -f $r/etc/mkinitcpio.conf.d/92-agros-hibernate.conf ]] || fail "no mkinitcpio drop-in"
grep -q '^grub-mkconfig -o' <<<"$(calls)" || fail "GRUB's menu not made again: $(calls)"
! grep -q mkinitcpio <<<"$(calls)" || fail "a systemd boot image made again for nothing: $(calls)"
"$s" status >/dev/null || fail "status says off after enable: $("$s" status)"
rm -f "$t/calls"
run enable
[[ $rc == 0 && $out == *"already on"* && -z $(calls) ]] || fail "enable again: $rc $out $(calls)"
# Disable: all of it out, fstab as it was
run disable
((rc == 0)) || fail "disable failed ($rc): $out"
cmp -s "$r/etc/fstab" "$t/fstab.orig" || fail "fstab not as it was: $(cat "$r/etc/fstab")"
[[ ! -e $t/top/@swap && ! -e $r/swap ]] || fail "the subvolume or /swap left"
[[ ! -e $r/etc/default/grub.d/90-agros-hibernate.cfg && ! -e $r/etc/mkinitcpio.conf.d/92-agros-hibernate.conf ]] ||
    fail "a drop-in left"
! grep -q swapfile "$r/proc/swaps" || fail "the swap file still in use"
grep -q '^swapoff' <<<"$(calls)" && grep -q '^grub-mkconfig' <<<"$(calls)" || fail "disable's steps: $(calls)"
! "$s" status >/dev/null || fail "status says on after disable"
rm -f "$t/calls"
run disable
[[ $rc == 0 && $out == *"already off"* ]] || fail "disable again: $rc $out"

# A busybox boot image: made again, resume put before filesystems by the drop-in
fresh
echo 'HOOKS=(base udev autodetect block filesystems fsck)' >"$r/etc/mkinitcpio.conf"
run enable
((rc == 0)) || fail "enable (busybox) failed: $out"
grep -q '^mkinitcpio -P' <<<"$(calls)" || fail "a busybox boot image not made again: $(calls)"
hooks=$(bash -c '. "$1/etc/mkinitcpio.conf"; . "$1/etc/mkinitcpio.conf.d/92-agros-hibernate.conf"; echo "${HOOKS[*]}"' _ "$r")
[[ $hooks == "base udev autodetect block resume filesystems fsck" ]] || fail "busybox HOOKS: $hooks"
hooks=$(bash -c 'HOOKS=(base systemd filesystems); . "$1"; echo "${HOOKS[*]}"' _ "$r/etc/mkinitcpio.conf.d/92-agros-hibernate.conf")
[[ $hooks == "base systemd filesystems" ]] || fail "a systemd image got the resume hook: $hooks"

# zram below 10: this one still below it
fresh
sed -i 's/ 100$/ 5/' "$r/proc/swaps"
run enable
grep -q '^/swap/swapfile file .* 4$' "$r/proc/swaps" || fail "not below zram's priority 5: $(cat "$r/proc/swaps")"

# A step that fails: the ones before undone, said
fresh
MKSWAP_RC=1 run enable
((rc == 1)) || fail "a failed mkswapfile: exit $rc"
[[ $out == *"couldn't be made (btrfs filesystem mkswapfile)"*"Nothing was changed."* ]] || fail "a failed step: not said: $out"
cmp -s "$r/etc/fstab" "$t/fstab.orig" || fail "a failed step: fstab not put back: $(cat "$r/etc/fstab")"
[[ ! -e $t/top/@swap && ! -e $r/etc/default/grub.d/90-agros-hibernate.cfg ]] || fail "a failed step: its subvolume or drop-in left"

# A subvolume @swap of yours, with other files: refused, never deleted
fresh
mkdir -p "$t/top/@swap" && echo mine >"$t/top/@swap/notes"
run enable
((rc == 1)) || fail "someone's own @swap: exit $rc"
[[ -f $t/top/@swap/notes ]] || fail "someone's own @swap deleted"
cmp -s "$r/etc/fstab" "$t/fstab.orig" || fail "someone's own @swap: fstab changed"

# After a rollback to before it (fstab, drop-ins and /swap gone, the subvolume still there): enable reuses it (no new
# file), and disable deletes it (its space back)
fresh
mkdir -p "$t/top/@swap" && : >"$t/top/@swap/.agros-hibernate" && truncate -s 8G "$t/top/@swap/swapfile"
run enable
((rc == 0)) || fail "enable over a kept subvolume failed: $out"
! grep -q mkswapfile <<<"$(calls)" || fail "the kept swap file made again: $(calls)"
fresh
mkdir -p "$t/top/@swap" && : >"$t/top/@swap/.agros-hibernate" && truncate -s 8G "$t/top/@swap/swapfile"
run disable
[[ $rc == 0 && ! -e $t/top/@swap ]] || fail "a rollback's leftover subvolume not deleted: $rc $out"

# A swap file still in use (swapoff fails): left as it is
fresh
run enable
cp "$r/etc/fstab" "$t/fstab.on"
SWAPOFF_RC=1 run disable
((rc == 1)) || fail "swapoff failed: exit $rc"
cmp -s "$r/etc/fstab" "$t/fstab.on" && [[ -f $t/top/@swap/swapfile && -f $r/etc/default/grub.d/90-agros-hibernate.cfg ]] ||
    fail "swapoff failed but things were taken out"

# --help, and an option it doesn't know
[[ $("$s" --help) == *"agros-hibernate enable"* ]] || fail "--help"
rc=0; out=$("$s" --nope 2>&1) || rc=$?
[[ $rc == 2 && $out == *--nope* ]] || fail "an unknown option: $rc $out"
echo "ok agros-hibernate"
