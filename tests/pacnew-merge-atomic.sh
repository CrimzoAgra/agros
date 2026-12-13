#!/usr/bin/env bash
# pacnew-merge writes the merged file over yours in place (cat merged >mine): a write cut short (a full disk) leaves
# your config truncated (pacman.conf, mkinitcpio.conf, default/grub...), the .pacnew kept, nothing said. A merge that
# can't be written must leave yours whole (written beside it and renamed over it)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
stub pacman 'case $1 in -Qqo) echo pkg ;; -Q) echo "pkg 2-1" ;; esac'
export PATH=$t/bin:$PATH AGROS_ETC=$t/etc PACMAN_LOG=$t/pacman.log PACMAN_CACHE=$t/cache PACNEW_BACKUP=$t/backup
mkdir -p "$t/etc" "$t/cache" "$t/pkg/etc"
# the previous version (1-1): 40 lines; yours: line 1 edited; the new one: line 40 changed (no overlap: a clean merge)
seq -f 'setting_%g = value value value value' 1 40 >"$t/pkg/etc/app.conf"
bsdtar --zstd -cf "$t/cache/pkg-1-1-x86_64.pkg.tar.zst" -C "$t/pkg" etc
{ echo "[2026-11-02T10:00:00+0000] [ALPM] installed pkg (1-1)"
  echo "[2026-11-03T10:00:00+0000] [ALPM] warning: /etc/app.conf installed as /etc/app.conf.pacnew"
  echo "[2026-11-03T10:00:00+0000] [ALPM] upgraded pkg (1-1 -> 2-1)"; } >"$t/pacman.log"
sed 's/^setting_1 = .*/setting_1 = MINE/' "$t/pkg/etc/app.conf" >"$t/etc/app.conf"
sed 's/^setting_40 = .*/setting_40 = NEW/' "$t/pkg/etc/app.conf" >"$t/etc/app.conf.pacnew"
want=$(sed 's/^setting_40 = .*/setting_40 = NEW/' "$t/etc/app.conf")
mine=$(cat "$t/etc/app.conf")
# The disk fills as the merge is written: its write stops 200 bytes in, failing (ENOSPC), as a full disk's does. (cat:
# what writes it, stood in for)
stub cat 'if [[ $1 == */merged ]]; then head -c 200 "$1"; echo "cat: write error: No space left on device" >&2; exit 1; fi; exec /usr/bin/cat "$@"'
"$here/.local/bin/pacnew-merge" >/dev/null 2>&1 || true
rm -f "$t/bin/cat"
got=$(cat "$t/etc/app.conf")
[[ $got == "$mine" || $got == "$want" ]] ||
    fail "a merge cut short left /etc/app.conf truncated ($(wc -l <"$t/etc/app.conf") of 40 lines), nothing said"
echo "ok pacnew-merge-atomic"
