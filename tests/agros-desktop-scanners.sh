#!/usr/bin/env bash
# Scanners found with no driver: Scanner (agros-apps, AgrOS's own) brings SANE's driverless backends (sane-airscan:
# eSCL and WSD, what network and most recent USB scanners speak), and agros-desktop brings ipp-usb (IPP over USB, which
# those use for USB ones; CUPS too). No printer maker's own driver: HP's (HPLIP) was one Deskjet's
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
deps=$(sed -n '/^depends=(/,/^)/p' "$here/packages/agros-desktop/PKGBUILD" | sed 's/#.*//' | tr -s ' \n' '\n')
grep -qx ipp-usb <<<"$deps" || fail "agros-desktop doesn't install ipp-usb: USB scanners and printers not found"
apps=$(sed -n '/^depends=(/,/^)/p' "$here/packages/agros-apps/PKGBUILD" | sed 's/#.*//' | tr -s " '\n" '\n')
grep -qx sane-airscan <<<"$apps" || fail "agros-apps (Scanner) doesn't bring sane-airscan: network and USB scanners not found"
! grep -qx -e hplip -e simple-scan <<<"$deps" || fail "agros-desktop still installs HP's driver or Document Scanner's package"
echo "ok agros-desktop-scanners"
