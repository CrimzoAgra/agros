#!/usr/bin/env bash
# agros-boot keeps Logitech's HID++ driver out of the boot image alone (its headset's probe held the hand-over to the
# system ~7 s): its mkinitcpio hook puts a modprobe.d blacklist into the image, the drop-in adds the hook to HOOKS once
# (wherever HOOKS is set, twice read: no second copy), and the package installs all three where they're read
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
b=$here/packages/agros-boot
added=$( (add_file() { echo "$1 -> $2"; }; . "$b/initrd-modules-hook"; build) )
[[ $added == "/usr/lib/agros/initcpio/agros-initrd-modprobe.conf -> /etc/modprobe.d/agros-initrd.conf" ]] ||
    fail "the hook doesn't put the blacklist into the image's modprobe.d: $added"
grep -qx 'blacklist hid_logitech_hidpp' "$b/agros-initrd-modprobe.conf" || fail "Logitech's HID++ driver not kept out"
hooks=$(HOOKS=(base systemd modconf keyboard); . "$b/mkinitcpio-initrd-modules.conf"; . "$b/mkinitcpio-initrd-modules.conf"; echo "${HOOKS[*]}")
[[ $hooks == "base systemd modconf keyboard agros-initrd-modules" ]] || fail "the hook not added to HOOKS once: $hooks"
for f in 'usr/lib/initcpio/install/agros-initrd-modules' 'usr/lib/agros/initcpio/agros-initrd-modprobe.conf' \
    'etc/mkinitcpio.conf.d/92-agros-initrd-modules.conf'; do
    grep -qF "\$pkgdir/$f\"" "$b/PKGBUILD" || fail "agros-boot doesn't install $f"
done
echo "ok initrd-modules"
