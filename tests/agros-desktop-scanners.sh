#!/usr/bin/env bash
# Scanners other than HP's found: agros-desktop brings SANE's driverless backend (sane-airscan: eSCL and WSD, what
# network and most recent USB scanners speak) and ipp-usb (IPP over USB, which that backend uses for USB ones), beside
# HPLIP. Nothing it installs pulls them in (sane only suggests sane-airscan): without them Document Scanner found only
# HP's
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
deps=$(sed -n '/^depends=(/,/^)/p' "$here/packages/agros-desktop/PKGBUILD" | sed 's/#.*//' | tr -s ' \n' '\n')
for p in sane simple-scan sane-airscan ipp-usb; do
    grep -qx -- "$p" <<<"$deps" || fail "agros-desktop doesn't install $p: scanners other than HP's not found"
done
echo "ok agros-desktop-scanners"
