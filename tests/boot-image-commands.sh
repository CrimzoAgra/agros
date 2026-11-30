#!/usr/bin/env bash
# boot-rollback and snapshot-overlay run in the boot image, which has only the programs agros-boot's mkinitcpio hook
# (snapshot-overlay-hook: its "map add_binary" line) puts in, and systemd's own (systemctl). Run here with nothing else
# on PATH: a program one of them starts that the hook leaves out ("command not found") failed only in the boot image,
# at a real failed update's rollback (the system from before it never brought back) or a snapshot booted from the menu
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
hook=$here/packages/agros-boot/snapshot-overlay-hook
read -ra listed <<<"$(sed -n 's/^[[:space:]]*map add_binary //p' "$hook")"
((${#listed[@]} > 5)) || fail "no add_binary list read from $hook"
listed+=(systemctl)  # (systemd's hook's)
mkdir -p "$t/only"
# Stand-ins for those that would change this machine (each only where the hook lists it: a stand-in never covers for
# one it left out): btrfs and find as tests/boot-rollback.sh has them (folders for subvolumes), the rest noted
top=$t/top
only_stub() {
    [[ " ${listed[*]} " == *" $1 "* ]] || return 0
    printf '#!/bin/bash\n%s\n' "$2" >"$t/only/$1" && chmod +x "$t/only/$1"
}
# (the stand-ins' own programs by their full paths: not the boot image's to have)
cp=$(command -v cp) rm=$(command -v rm) grep=$(command -v grep) mkdir=$(command -v mkdir)
only_stub btrfs "case \"\$1 \$2\" in
    'subvolume snapshot') $cp -a \"\$3\" \"\$4\" ;;
    'subvolume show') $grep -qxF \"\${3#$top/@/}\" $t/subs ;;
    'subvolume delete') $rm -rf \"\$3\" ;;
    'property get') echo ro=true ;;
esac"
only_stub find "while read -r rel; do [[ -d \$1/\$rel ]] && printf '%s\\0' \"\$1/\$rel\"; done <$t/subs"
only_stub systemctl "echo \"systemctl \$*\" >>$t/calls"
only_stub findmnt "echo btrfs"
only_stub mount "echo \"mount \$*\" >>$t/calls"
only_stub mktemp "$mkdir -p $t/ram && echo $t/ram"
# The rest the programs themselves
for b in "${listed[@]}"; do
    [[ ! -e $t/only/$b ]] || continue
    p=$(command -v "$b") || { skipped "no $b here"; continue; }
    ln -s "$p" "$t/only/$b"
done
# A program not found, noted by bash itself in the scripts it runs (its hook, passed on to them as an exported
# function): also one whose error is sent to /dev/null there. And bash's own message, for one that isn't
command_not_found_handle() { echo "$1" >>"$MISSING_LOG"; echo "$0: $1: command not found" >&2; return 127; }
export -f command_not_found_handle
export MISSING_LOG=$t/missing
missing() {
    { cat "$MISSING_LOG" 2>/dev/null; grep -i 'command not found' <<<"$1" | grep -v "$top"; } | sort -u
    rm -f "$MISSING_LOG"
}

# boot-rollback, brought back and undone (the snapshots not movable): every program it runs there
fresh() {
    rm -rf "$top"; mkdir -p "$top/@/.snapshots/5/snapshot/.snapshots" "$top/@/.snapshots/5/snapshot/var/lib/machines" \
        "$top/@/var/lib/machines/m1"
    echo new >"$top/@/version"; echo old >"$top/@/.snapshots/5/snapshot/version"
    printf '%s\n' .snapshots var/lib/machines >"$t/subs"
}
echo 'BOOT_IMAGE=/@/.snapshots/5/snapshot/boot/vmlinuz root=UUID=1234 rw rootflags=subvol=@ agros.rollback=@/.snapshots/5/snapshot' >"$t/cmdline"
fresh
out=$(BOOT_ROLLBACK_TOP=$top BOOT_ROLLBACK_CMDLINE=$t/cmdline PATH=$t/only "$here/packages/agros-boot/boot-rollback" 2>&1) ||
    fail "boot-rollback failed with the boot image's programs: $out"
m=$(missing "$out"); [[ -z $m ]] || fail "boot-rollback runs a program the boot image doesn't have: $m"
[[ $(cat "$top/@/version") == old ]] || fail "boot-rollback didn't bring the snapshot back with the boot image's programs: $out"
fresh
rmdir "$top/@/.snapshots/5/snapshot/.snapshots"
out=$(BOOT_ROLLBACK_TOP=$top BOOT_ROLLBACK_CMDLINE=$t/cmdline PATH=$t/only "$here/packages/agros-boot/boot-rollback" 2>&1) || true
m=$(missing "$out"); [[ -z $m ]] || fail "boot-rollback's undo runs a program the boot image doesn't have: $m"
[[ $(cat "$top/@/version") == new && $out == *"restarts into the system as it was"* ]] || fail "boot-rollback's undo failed: $out"

# snapshot-overlay, a read-only snapshot made writable
rm -f "$t/calls"
out=$(PATH=$t/only "$t/only/bash" "$here/packages/agros-boot/snapshot-overlay" 2>&1) || fail "snapshot-overlay failed: $out"
m=$(missing "$out"); [[ -z $m ]] || fail "snapshot-overlay runs a program the boot image doesn't have: $m"
grep -q '^mount -t overlay ' "$t/calls" 2>/dev/null || fail "snapshot-overlay didn't get to its overlay: $out"
ok_line boot-image-commands
