#!/usr/bin/env bash
# agros-secureboot in a throwaway root (AGROS_ROOT), sbctl, grub-install and pacman stand-ins (none of the machine's on
# PATH): a set-up in Setup Mode installs GRUB as CachyOS's guide has it (--modules=tpm --disable-shim-lock, its own EFI
# folder), signs GRUB and the kernels with -s (not CachyOS's -eac one, signed by CachyOS), a fallback that was a copy of
# GRUB replaced and signed (another one left alone), fwupd's with -o, and only then enrolls the keys, always with
# Microsoft's (-m). Refused, nothing changed: not an administrator, legacy BIOS, no GRUB, a snapshot booted, GRUB's
# folder not one, Setup Mode off (how to enter it said), Secure Boot on with keys not made here, no sbctl and no yes,
# no yes to go on. A step that fails stops before the keys go in. Already set up: only signed again. Every refusal
# says how to undo (Secure Boot off in the firmware)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
s=$here/.local/bin/agros-secureboot
r=$t/root
mkdir -p "$t/sys"
for x in bash sh env sed grep cat cp rm mkdir awk readlink mv chmod tail ln touch od tr cmp date; do
    ln -s "$(command -v "$x")" "$t/sys/$x"
done
calls() { cat "$t/calls" 2>/dev/null; }
note() { printf 'echo "%s $*" >>%s/calls' "$1" "$t"; }
sbctl_code="$(note sbctl)
case \$1 in
    status) [ \"\$2\" = --json ] && echo \"{\\\"installed\\\":\${KEYS:-false}}\" ;;
    sign) [ \"\${SIGN_RC:-0}\" = 0 ] || exit 1 ;;
    enroll-keys) exit \${ENROLL_RC:-0} ;;
esac"
stub grub-install "$(note grub-install)
[ \"\${GRUB_INSTALL_RC:-0}\" = 0 ] || exit 1; echo 'new GNU GRUB' >$r/boot/efi/EFI/cachyos/grubx64.efi"
# (sbctl's stand-in kept aside: pacman's "installs" it)
printf '#!/bin/bash\n%s\n' "$sbctl_code" >"$t/sbctl" && chmod +x "$t/sbctl"
stub pacman "$(note pacman)
cp $t/sbctl $t/bin/sbctl"
stub findmnt 'case "$*" in
    "-no FSTYPE --mountpoint /boot/efi") echo vfat ;;
    "-no FSTYPE /") echo "${FS:-btrfs}" ;;
esac'
stub efibootmgr ':'
stub id 'echo "${GROUPS_OF:-agros wheel}"'
stub sudo "$(note sudo)"
export PATH=$t/bin:$t/sys AGROS_ROOT=$r
for x in grub-install pacman findmnt sudo; do
    [[ $(command -v "$x") == "$t/bin/$x" ]] || fail "$x isn't the stand-in: $(command -v "$x")"
done
G=8be4df61-93ca-11d2-aa0d-00e098032b8c
efivar() { printf '\007\000\000\000'"\\00$2" >"$r/sys/firmware/efi/efivars/$1-$G"; }
fresh() {
    rm -rf "$r" "$t/calls" "$t/bin/sbctl"
    cp "$t/sbctl" "$t/bin/sbctl" && chmod +x "$t/bin/sbctl"
    mkdir -p "$r/sys/firmware/efi/efivars" "$r/usr/lib/agros" "$r/boot/efi/EFI/cachyos" "$r/boot/efi/EFI/Microsoft/Boot" \
        "$r/boot/efi/EFI/BOOT" "$r/usr/lib/fwupd/efi" "$r/var/lib/agros"
    efivar SecureBoot 0
    efivar SetupMode 1
    echo 'old GNU GRUB' >"$r/boot/efi/EFI/cachyos/grubx64.efi"
    cp "$r/boot/efi/EFI/cachyos/grubx64.efi" "$r/boot/efi/EFI/BOOT/BOOTX64.EFI"
    echo windows >"$r/boot/efi/EFI/Microsoft/Boot/bootmgfw.efi"
    touch "$r/boot/vmlinuz-linux-cachyos" "$r/boot/vmlinuz-linux-cachyos-lts" "$r/boot/vmlinuz-linux-cachyos-eac" \
        "$r/usr/lib/fwupd/efi/fwupdx64.efi"
    printf '#!/bin/sh\nexit ${GRUB_RC:-0}\n' >"$r/usr/lib/agros/boot-loader" && chmod +x "$r/usr/lib/agros/boot-loader"
}
# run <answers> [args]: its questions answered from <answers> (one per line)
run() { local a=$1; shift; rc=0; out=$(printf '%b' "$a" | "$s" "$@" 2>&1) || rc=$?; }
refused() {
    ((rc == 1)) || fail "$1: exit $rc: $out"
    [[ $out == *"Nothing was changed."*"turn Secure Boot off in the firmware"* ]] || fail "$1: no 'nothing changed' and undo: $out"
    ! grep -qE '^(grub-install|sbctl (create-keys|sign|enroll)|pacman)' <<<"$(calls)" || fail "$1: something changed: $(calls)"
    [[ ! -e $r/var/lib/agros/secureboot ]] || fail "$1: marked set up"
}
enrolled() { grep -q '^sbctl enroll-keys' <<<"$(calls)"; }

# Not an administrator: refused, no sudo; an administrator: through sudo
fresh; AGROS_EUID=1000 GROUPS_OF="agros users" run ''; refused "not an administrator"
[[ $out == *"Only an administrator"* && -z $(calls) ]] || fail "not an administrator: $out $(calls)"
fresh; AGROS_EUID=1000 run ''
[[ $(calls) == "sudo "*/agros-secureboot ]] || fail "an administrator's run not through sudo: $(calls)"

# Each refusal
fresh; rm -r "$r/sys/firmware/efi"; run 'y\ny\n'; refused "legacy BIOS"; [[ $out == *"legacy (BIOS)"* ]] || fail "BIOS: $out"
fresh; GRUB_RC=1 run 'y\ny\n'; refused "no GRUB"
fresh; FS=overlay run 'y\ny\n'; refused "a snapshot booted"
fresh; mkdir -p "$r/boot/efi/EFI/other" && touch "$r/boot/efi/EFI/other/grubx64.efi"; run 'y\ny\n'; refused "two GRUBs"
fresh; efivar SetupMode 0; run 'y\ny\n'; refused "Setup Mode off"
[[ $out == *"systemctl reboot --firmware-setup"*"Delete all"* ]] || fail "Setup Mode off: how to enter it not said: $out"
fresh; efivar SetupMode 0; efivar SecureBoot 1; run 'y\ny\n'; refused "Secure Boot on with keys not made here"
fresh; rm "$t/bin/sbctl"; run 'n\n'; refused "no sbctl, no yes"
[[ $out == *"pacman -S sbctl"* ]] || fail "no sbctl: how to get it not said: $out"
fresh; run 'n\n'; refused "no yes to go on"
[[ $out == *"BitLocker"*"recovery key"* ]] || fail "the BitLocker warning not said: $out"
fresh; run ''; refused "no answer (no terminal)"

# The set-up: GRUB, keys, signing, then the keys in with Microsoft's
fresh
run 'y\n'
((rc == 0)) || fail "set-up failed ($rc): $out"
c=$(calls)
grep -qx 'grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=cachyos --modules=tpm --disable-shim-lock' <<<"$c" ||
    fail "GRUB not installed as CachyOS's guide has it: $c"
grep -qx 'sbctl create-keys' <<<"$c" || fail "no keys made: $c"
for f in boot/efi/EFI/cachyos/grubx64.efi boot/vmlinuz-linux-cachyos boot/vmlinuz-linux-cachyos-lts boot/efi/EFI/BOOT/BOOTX64.EFI; do
    grep -qx "sbctl sign -s $r/$f" <<<"$c" || fail "$f not signed with -s: $c"
done
! grep -q 'vmlinuz-linux-cachyos-eac' <<<"$c" || fail "CachyOS's -eac kernel signed again: $c"
! grep -q 'bootmgfw' <<<"$c" || fail "Windows' boot manager touched: $c"
grep -qx "sbctl sign -s -o $r/usr/lib/fwupd/efi/fwupdx64.efi.signed $r/usr/lib/fwupd/efi/fwupdx64.efi" <<<"$c" || fail "fwupd not signed: $c"
[[ $(grep '^sbctl enroll-keys' <<<"$c") == "sbctl enroll-keys -m" ]] || fail "keys enrolled other than with -m: $c"
[[ $(tail -1 <<<"$c") == "sbctl enroll-keys -m" ]] || fail "the keys went in before the signing: $c"
cmp -s "$r/boot/efi/EFI/BOOT/BOOTX64.EFI" "$r/boot/efi/EFI/cachyos/grubx64.efi" || fail "the fallback isn't the new GRUB"
[[ $(cat "$r/boot/efi/EFI/BOOT/BOOTX64.EFI.agros-orig") == "old GNU GRUB" ]] || fail "the old fallback not kept"
[[ -s $r/var/lib/agros/secureboot ]] || fail "not marked set up"
[[ $out == *"turn Secure Boot on"*"turn Secure Boot off in the firmware"* ]] || fail "what's next and the undo not said: $out"

# Keys already made: not made again. A fallback that isn't GRUB's copy: left alone
fresh; echo other >"$r/boot/efi/EFI/BOOT/BOOTX64.EFI"
KEYS=true run 'y\n'
((rc == 0)) || fail "set-up with keys failed: $out"
! grep -q 'create-keys' <<<"$(calls)" || fail "keys made again: $(calls)"
[[ $(cat "$r/boot/efi/EFI/BOOT/BOOTX64.EFI") == other ]] && ! grep -q BOOTX64 <<<"$(calls)" || fail "another fallback touched"

# No sbctl, yes: installed, then on
fresh; rm "$t/bin/sbctl"
run 'y\ny\n'
((rc == 0)) || fail "set-up after installing sbctl failed: $out"
grep -qx 'pacman -S --needed --noconfirm sbctl' <<<"$(calls)" && enrolled || fail "sbctl not installed or no set-up: $(calls)"

# A step that fails: stopped before the keys go in, said, not marked
for f in GRUB_INSTALL_RC SIGN_RC ENROLL_RC; do
    fresh
    env "$f=1" bash -c 'printf "y\n" | "$0"' "$s" >"$t/out" 2>&1 && fail "$f: no failure"
    out=$(cat "$t/out")
    [[ $out == *"Secure Boot is still off"*"turn Secure Boot off in the firmware"* ]] || fail "$f: not said: $out"
    [[ ! -e $r/var/lib/agros/secureboot ]] || fail "$f: marked set up"
    [[ $f == ENROLL_RC ]] || ! enrolled || fail "$f: the keys went in after a failure: $(calls)"
done

# Already set up, Secure Boot on: only signed again; set up, not on yet: said to turn it on
fresh; efivar SetupMode 0; efivar SecureBoot 1; echo "2026-12-10, GRUB in EFI/cachyos" >"$r/var/lib/agros/secureboot"
run ''
((rc == 0)) || fail "already set up: exit $rc: $out"
grep -q '^sbctl sign -s' <<<"$(calls)" && ! grep -qE '^(grub-install|sbctl enroll)' <<<"$(calls)" || fail "already set up: $(calls)"
fresh; efivar SetupMode 0; echo "2026-12-10" >"$r/var/lib/agros/secureboot"
run ''
[[ $rc == 0 && $out == *"turn Secure Boot on"* ]] && ! enrolled || fail "set up, not on yet: $rc $out $(calls)"

# --status as anyone: read only, the firmware's state said
fresh; AGROS_EUID=1000 run '' --status
[[ $rc == 0 && $out == *"Secure Boot: off"*"Setup Mode: on"* ]] || fail "--status: $rc $out"
[[ -z $(calls) ]] || fail "--status ran something: $(calls)"
[[ $("$s" --help) == *"agros-secureboot --status"* ]] || fail "--help"
rc=0; out=$("$s" --nope 2>&1) || rc=$?
[[ $rc == 2 && $out == *--nope* ]] || fail "an unknown option: $rc $out"
echo "ok agros-secureboot"
