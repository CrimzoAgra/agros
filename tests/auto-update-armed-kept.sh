#!/usr/bin/env bash
# auto-update --install after Updates armed the boots' watch this session (update-apps installed a kernel or driver:
# --pre-update took snapshot 41, --watch-boots armed it, agros_trial=2, never booted yet). boot-trial pending says
# nothing for 2, so the shutdown's install takes a new snapshot of the system as it is now (Updates' kernel in it, never
# booted) and arms that in 41's place: a kernel that then fails to boot is rolled back to a snapshot with that same
# kernel. The snapshot armed and not yet booted is from before both: it must stay the one to come back to
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin" "$t/lbin" "$t/pac/sync" "$t/au/db/sync" "$t/boot" "$t/snaps/41"
for f in "$here"/.local/bin/*; do ln -s "$f" "$t/lbin/${f##*/}"; done
lstub() { rm -f "$t/lbin/$1"; printf '#!/bin/bash\n%s\n' "$2" >"$t/lbin/$1"; chmod +x "$t/lbin/$1"; }
lstub update-first 'exit 0'
lstub update-gate 'cp "$1" "$2"'
lstub update-kinds 'exit 0'
lstub pacman-answer 'shift; exec "$@"'
lstub conflict-hold 'exit 1'
lstub soname-broken 'exit 0'
lstub pacnew-merge 'exit 0'
lstub battery-low 'exit 1'
lstub pacman-lock-holder 'exit 1'
sed -e "s|/var/lib/auto-update|$t/au|g" -e "s|/var/lib/pacman|$t/pac|g" -e "s|/var/log/auto-update.log|$t/log|g" \
    -e "s|for m in /boot /boot/efi /efi|for m in $t/boot|" -e "s|/etc/grub.d/41_snapshots-btrfs|$t/grub-btrfs|g" \
    -e "s|/usr/lib/agros/bin/|$t/lbin/|g" -e "s|/usr/lib/agros/boot-trial|$t/boot-trial|g" \
    -e "s|/usr/share/agros/retired|$t/retired|g" -e "s|/etc/pacman.conf|$t/pacman.conf|g" \
    "$here/packages/agros-system/auto-update" >"$t/auto-update"
printf '[options]\n' >"$t/pacman.conf"
# boot-trial: armed with 41 (agros_trial=2: Updates' --watch-boots, not booted yet, so not "pending")
stub boot-trial 'case $1 in pending) exit 1 ;; snapshot) echo @/.snapshots/41/snapshot; exit 0 ;; esac; echo "boot-trial $*" >>'"$t"'/calls'
mv "$t/bin/boot-trial" "$t/boot-trial"
# pacman: a new Qt and its shell rebuild waited for the boot's builds (Updates' --runtimes-later): it installs now
stub pacman 'case $1 in
    -Qu) echo "foo 1-1 -> 2-1" ;;
    -Su) echo "pacman $*" >>'"$t"'/calls ;;
    -Qdttq) exit 1 ;;
esac; exit 0'
stub snapper 'case " $* " in *" create "*) echo 42 ;; esac; exit 0'
stub systemctl '[ "$1" != list-jobs ] || echo "  41 poweroff.target start waiting"; exit 0'
stub findmnt 'exit 0'
stub mountpoint 'exit 1'
stub modprobe 'exit 0'
stub plymouth 'exit 1'
chmod +x "$t/auto-update"
echo old >"$t/pac/sync/core.db"
echo new >"$t/au/db/sync/core.db"
: >"$t/au/db/complete"
PATH=$t/bin:$PATH AGROS_SNAPSHOTS=$t/snaps "$t/auto-update" --install >/dev/null 2>&1 || fail "the install failed: $(cat "$t/log")"
grep -q '^pacman -Su' "$t/calls" || fail "nothing installed: $(cat "$t/calls")"
! grep -q '^boot-trial arm /.snapshots/42/snapshot' "$t/calls" ||
    fail "the snapshot armed by Updates (41, from before its never-booted kernel) replaced by one taken after it (42): $(paste -sd'|' "$t/calls")"
echo "ok auto-update-armed-kept"
