#!/usr/bin/env bash
# auto-update --install after an install cut off, on a full disk: recover can't put pacman's lists back (restore fails,
# says "tried again at the next start"), but the install then goes on and throws away the copies it kept (rm -rf prev),
# so the older lists are gone for good. The install fails on the same full disk, and pacman stays on lists newer than
# its packages: the partial upgrade those copies are kept to prevent
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin" "$t/lbin" "$t/pac/sync" "$t/au/db/sync" "$t/au/prev" "$t/au/copied" "$t/boot"
# agros-scripts' helpers: the repo's, but those that would look at this machine, stand-ins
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
stub boot-trial 'case $1 in pending|snapshot) exit 1 ;; esac; echo "boot-trial $*" >>'"$t"'/calls'
mv "$t/bin/boot-trial" "$t/boot-trial"
# pacman: foo waits; its install fails (the disk full)
stub pacman 'case $1 in
    -Qu) echo "foo 1-1 -> 2-1" ;;
    -Su) echo "pacman $*" >>'"$t"'/calls; echo "error: Partition / too full"; exit 1 ;;
    -Qdttq) exit 1 ;;
esac; exit 0'
stub snapper 'case " $* " in *" create "*) echo 42 ;; esac; exit 0'
stub systemctl '[ "$1" != list-jobs ] || echo "  41 poweroff.target start waiting"; exit 0'
stub findmnt 'exit 0'
stub mountpoint 'exit 1'
stub modprobe 'exit 0'
stub plymouth 'exit 1'
# cp: nothing copied out of the kept lists (the disk full); the rest as cp does
stub cp 'for a; do case $a in '"$t"'/au/prev/*) exit 1 ;; esac; done; exec /usr/bin/cp "$@"'
chmod +x "$t/auto-update"
# An install cut off: pacman on the download's lists, the ones from before kept aside, marked unfinished
echo new >"$t/pac/sync/core.db"
echo new >"$t/au/db/sync/core.db"
echo old >"$t/au/prev/core.db"
: >"$t/au/installing"
: >"$t/au/db/complete"
PATH=$t/bin:$PATH AGROS_SNAPSHOTS=$t/snaps "$t/auto-update" --install >/dev/null 2>&1 || true
grep -q "couldn't all be put back" "$t/log" || fail "the restore didn't fail as set up: $(cat "$t/log")"
[[ $(cat "$t/pac/sync/core.db") == old || $(cat "$t/au/prev/core.db" 2>/dev/null) == old ]] ||
    fail "the lists from before the cut-off install are gone (prev: $(ls "$t/au/prev" 2>&1 | paste -sd' '); installing: $([[ -e $t/au/installing ]] && echo kept || echo gone)), pacman left on the newer ones: $(grep -v '^=====' "$t/log" | paste -sd'|')"
echo "ok auto-update-recover-full-disk"
