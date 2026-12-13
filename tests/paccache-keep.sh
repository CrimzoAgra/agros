#!/usr/bin/env bash
# pacman's package cache kept to the installed version and the one before (pacnew-merge's base), uninstalled packages'
# out (AgrOS's paccache drop-in): its commands as paccache takes them, your PACCACHE_ARGS last, installed where systemd
# reads it
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
f=$here/system/paccache/agros-keep.conf
[[ $(grep '^ExecStart=' "$f" | paste -sd'|') == 'ExecStart=|ExecStart=/usr/bin/paccache -rk2 $PACCACHE_ARGS|ExecStart=/usr/bin/paccache -ruk0 $PACCACHE_ARGS' ]] ||
    fail "the drop-in doesn't replace paccache's command with -rk2 and -ruk0: $(grep '^ExecStart' "$f" | paste -sd' ')"
grep -qF '"$pkgdir/usr/lib/systemd/system/paccache.service.d/50-agros-keep.conf"' "$here/packages/agros-system/PKGBUILD" ||
    fail "agros-system doesn't install the drop-in"
echo "ok paccache-keep"
