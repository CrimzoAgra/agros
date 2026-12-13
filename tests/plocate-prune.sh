#!/usr/bin/env bash
# The daily file index (plocate-updatedb) leaves Flatpak's store, the snapshots and USB drives out (AgrOS's drop-in:
# Flatpak's objects were 61% of it, 3.6 GB of memory a run): its command line as updatedb takes it, the drop-in installed
# where systemd reads it, and with a real updatedb those paths really left out
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
f=$here/system/plocate/agros-prune.conf
grep -qx 'ExecStart=' "$f" && grep -qx 'ExecStart=/usr/bin/updatedb --add-prunepaths "/var/lib/flatpak /.snapshots /run/media"' "$f" ||
    fail "the drop-in doesn't replace updatedb's command with Flatpak's store left out"
grep -qF '"$pkgdir/usr/lib/systemd/system/plocate-updatedb.service.d/50-agros-prune.conf"' "$here/packages/agros-system/PKGBUILD" ||
    fail "agros-system doesn't install the drop-in"
if command -v updatedb >/dev/null && command -v plocate >/dev/null; then
    mkdir -p "$t/root/var/lib/flatpak/repo" "$t/root/keep"
    touch "$t/root/var/lib/flatpak/repo/object" "$t/root/keep/file"
    updatedb -l 0 -U "$t/root" -o "$t/db" --add-prunepaths "$t/root/var/lib/flatpak" 2>/dev/null
    [[ $(plocate -d "$t/db" -c object) == 0 && $(plocate -d "$t/db" -c "$t/root/keep/file") == 1 ]] ||
        fail "updatedb's --add-prunepaths didn't leave the path out"
else
    skipped "no plocate"
fi
echo "ok plocate-prune"
