#!/usr/bin/env bash
# mouse-dpi: the DPI chosen set on each Logitech mouse Solaar lists, through a receiver ("  1: <name>") or connected
# straight, by Bluetooth or its cable (its name alone on a line, as "solaar show" prints a device with no slot number;
# skipped, those went without the DPI), the receiver itself and Solaar's version line left out; the mouse's onboard
# profile turned off first and marked, and turned back on with "Own" only where this turned it off
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/mdpi" "$t/home" "$t/profiles"
cp "$here/.local/bin/mouse-dpi" "$t/mdpi/"
# solaar: "show" as Solaar prints it; "config <device> <setting> [values]" for the two mice only (a receiver, or any
# other name: Solaar's "no online device found"), each mouse's onboard profile kept in $t/profiles/<name>
stub solaar "echo \"\$*\" >>$t/called
case \$1 in
show) cat <<'S'
solaar version 1.1.14

Bolt Receiver
  Device path  : /dev/hidraw1
  Has 1 paired device(s) out of a maximum of 6.

  1: MX Anywhere 3
     Device path  : None
     Protocol     : HID++ 4.5

MX Master 3S
     Device path  : /dev/hidraw4
     Protocol     : HID++ 4.5

S
    ;;
config)
    case \$2 in 'MX Anywhere 3' | 'MX Master 3S') ;; *) echo \"solaar: error: no online device found matching '\$2'\" >&2; exit 1 ;; esac
    p=\"$t/profiles/\$2\"
    case \$3 in
    onboard_profiles) if [ -n \"\${4:-}\" ]; then echo \"\$4\" >\"\$p\"; else echo \"onboard_profiles = \$(cat \"\$p\" 2>/dev/null || echo 'Profile 1')\"; fi ;;
    esac ;;
esac"
dpi() {  # dpi <the Settings app's choice, "" for Own>: mouse-dpi run with it
    # shellcheck disable=SC2016  # (expanded by the stand-in)
    printf '#!/bin/sh\n[ "$1 $2" = "get input.mouse_dpi" ] && echo %s\n' "'\"$1\"'" >"$t/mdpi/dots-settings"
    chmod +x "$t/mdpi/dots-settings"
    rm -f "$t/called"
    HOME=$t/home PATH=$t/bin:$PATH timeout 30 "$t/mdpi/mouse-dpi" >/dev/null 2>&1 || fail "mouse-dpi failed"
}
marks=$t/home/.local/state/mouse-dpi-profiles-off

# 1600 chosen: both mice, the one through the receiver and the one connected straight, set, their profiles turned off
# and marked; never the receiver or the version line taken for a mouse
dpi 1600
for m in 'MX Anywhere 3' 'MX Master 3S'; do
    grep -qxF "config $m dpi_extended X 1600" "$t/called" && grep -qxF "config $m dpi_extended Y 1600" "$t/called" ||
        fail "$m's DPI not set: $(cat "$t/called")"
    [[ $(cat "$t/profiles/$m" 2>/dev/null) == Disabled ]] || fail "$m's onboard profile not turned off"
    grep -qxF "$m" "$marks" || fail "$m not marked as turned off here"
done
[[ -z $(grep -E 'dpi_extended [XY]|onboard_profiles [A-Z]' "$t/called" | grep -vE '^config (MX Anywhere 3|MX Master 3S) ') ]] ||
    fail "the receiver or Solaar's version line taken for a mouse: $(cat "$t/called")"
! grep -q '^config solaar' "$t/called" || fail "Solaar's version line asked about as a mouse"
[[ $(grep -c . "$marks") == 2 ]] || fail "a mouse marked twice, or something else marked: $(cat "$marks")"

# Again (at the next login): nothing marked twice, the DPI set again
dpi 1600
[[ $(grep -c . "$marks") == 2 ]] || fail "marked again at the next run: $(cat "$marks")"

# A profile turned off in Solaar by you (not marked): Own leaves it off; the ones this turned off back on, unmarked
sed -i '/^MX Master 3S$/d' "$marks"
dpi ""
[[ $(cat "$t/profiles/MX Anywhere 3") == "Profile 1" ]] || fail "Own: the profile this turned off not back on"
[[ $(cat "$t/profiles/MX Master 3S") == Disabled ]] || fail "Own: a profile you turned off turned back on"
! grep -q 'dpi_extended [XY]' "$t/called" || fail "Own: a DPI set: $(cat "$t/called")"
[[ ! -s $marks ]] || fail "Own: still marked: $(cat "$marks")"
ok_line mouse-dpi
