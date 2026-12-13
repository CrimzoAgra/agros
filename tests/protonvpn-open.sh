#!/usr/bin/env bash
# protonvpn-open: Proton VPN already in the tray gets its menu's "Show" clicked (launching it again doesn't bring its
# window back); not running, or a tray menu without Show, starts the Flatpak with the arguments given
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
# (busctl: the tray item listed when $t/running exists; its menu in the shape busctl prints Proton VPN's real one, Show id 7)
# shellcheck disable=SC2016  # (expanded by the stand-ins)
stub busctl 'echo "busctl $*" >>"'"$t"'/calls"
case "$*" in
    "--user list --no-legend") echo "org.freedesktop.DBus 1 - - - - -"
        [ ! -e "'"$t"'/running" ] || echo "com.protonvpn.www.StatusNotifierItem-2-1 4242 python3 u :1.9 user@1000.service - -" ;;
    *GetLayout*) label=Show; [ ! -e "'"$t"'/no-show" ] || label=Hide
        printf "%s\n" "u(ia{sv}av) 7 0 1 \"children\" ai 3 1 7 5 3 (ia{sv}a(ia{sv}av)) 1 4 \"type\" s \"standard\" \"label\" s \"Disconnect\" \"enabled\" b true \"visible\" b true 0 (ia{sv}a(ia{sv}av)) 7 4 \"type\" s \"standard\" \"label\" s \"$label\" \"enabled\" b true \"visible\" b true 0 (ia{sv}a(ia{sv}av)) 5 4 \"type\" s \"standard\" \"label\" s \"Quit\" \"enabled\" b true \"visible\" b true 0" ;;
esac'
stub flatpak 'echo "flatpak $*" >>"'"$t"'/calls"'
open() { rm -f "$t/calls"; PATH=$t/bin:$PATH "$here/.local/bin/protonvpn-open" "$@"; }

# Not running: the Flatpak started, its arguments as given
open --start-minimized || fail "not running: failed"
grep -qx "flatpak run com.protonvpn.www --start-minimized" "$t/calls" || fail "not running, the Flatpak not started: $(cat "$t/calls")"
! grep -q "Event" "$t/calls" || fail "not running, yet a menu entry clicked"

# Running: Show (id 7) clicked on its tray item, the Flatpak not started again
touch "$t/running"
open || fail "running: failed"
grep -qx "busctl --user call com.protonvpn.www.StatusNotifierItem-2-1 /MenuBar com.canonical.dbusmenu Event isvu 7 clicked s  0" "$t/calls" ||
    fail "running, its Show entry not clicked: $(cat "$t/calls")"
! grep -q "^flatpak" "$t/calls" || fail "running, the Flatpak started again: $(cat "$t/calls")"

# Running but its menu has no Show (a version that renamed it): the Flatpak started rather than nothing done
touch "$t/no-show"
open || fail "no Show entry: failed"
grep -qx "flatpak run com.protonvpn.www" "$t/calls" || fail "no Show entry, nothing opened: $(cat "$t/calls")"
! grep -q "Event" "$t/calls" || fail "no Show entry, yet something clicked: $(cat "$t/calls")"
echo "ok protonvpn-open"
