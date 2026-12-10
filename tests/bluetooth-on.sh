#!/usr/bin/env bash
# bluetooth-on (at login) with bluetoothctl, rfkill and sleep stand-ins: Bluetooth switched on at login (the adapter can
# come up off), unless it was off when you last left (its note, written by --save at logout or shutdown: it was switched
# back on at every login, whatever you'd chosen). --save: on, the note gone; off, noted; no answer, the note left as
# it was
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin" "$t/sys/hci0"
# bluetoothctl: "show" answers Powered: $BT_POWERED (nothing at all without it: bluetoothd not answering)
cat >"$t/bin/bluetoothctl" <<STUB
#!/bin/sh
echo "bluetoothctl \$*" >>"$t/calls"
[ "\$1" != show ] || [ -z "\$BT_POWERED" ] || echo "	Powered: \$BT_POWERED"
STUB
for c in rfkill sleep; do printf '#!/bin/sh\necho "%s $*" >>"%s/calls"\n' "$c" "$t" >"$t/bin/$c"; done
chmod +x "$t/bin/"*
mark=$t/.local/state/agros/bluetooth-off
bt() { rm -f "$t/calls"; HOME=$t BT_SYSFS=$t/sys PATH=$t/bin:$PATH timeout 20 "$here/.local/bin/bluetooth-on" "$@"; }

# Nothing noted (a new account): switched on
bt || fail "bluetooth-on failed"
grep -qx 'bluetoothctl power on' "$t/calls" && grep -qx 'rfkill unblock bluetooth' "$t/calls" || fail "not switched on at login: $(cat "$t/calls")"
# Left off at logout or shutdown: noted, and not switched on at the next login
BT_POWERED=no bt --save || fail "--save failed"
[[ -e $mark ]] || fail "Bluetooth off as you left not noted"
grep -q 'power' "$t/calls" && fail "--save changed Bluetooth: $(cat "$t/calls")"
bt || fail "bluetooth-on failed with Bluetooth left off"
[[ ! -e $t/calls ]] || fail "Bluetooth you left off switched on at login: $(cat "$t/calls")"
# bluetoothd not answering as you leave: the note as it was
bt --save
[[ -e $mark ]] || fail "the note dropped with no answer from bluetoothd"
# Left on: the note gone, switched on at login (the adapter can come up off)
BT_POWERED=yes bt --save
[[ ! -e $mark ]] || fail "Bluetooth left on, still noted as off"
bt && grep -qx 'bluetoothctl power on' "$t/calls" || fail "Bluetooth left on not switched on at login: $(cat "$t/calls")"
# No adapter: nothing asked, nothing noted (bluetoothctl would wait for bluetoothd forever)
rmdir "$t/sys/hci0"
BT_POWERED=no bt --save; bt
[[ ! -e $t/calls && ! -e $mark ]] || fail "bluetoothctl asked, or a note written, with no adapter: $(cat "$t/calls" 2>&1)"
echo "ok bluetooth-on"
