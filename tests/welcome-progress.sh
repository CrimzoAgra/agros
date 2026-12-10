#!/usr/bin/env bash
# agros-welcome's first login says how it's going: "Setting up your apps…" (low urgency) as it starts, replaced (the
# same notification) by "AgrOS is ready" at the end
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
h=$t/home sb=$t/bin; mkdir -p "$h/.local/bin" "$sb"
for c in qs caelestia hyprctl gsettings systemctl pacman foot flock spicetify; do
    printf '#!/bin/sh\n[ "$1 $2" = "list --all" ] && echo /x/quickshell/caelestia/shell.qml\nexit 0\n' >"$sb/$c"
done
cp -R "$here/.local/bin/." "$h/.local/bin/"
for c in lutris-library caelestia-overlay caelestia-restart qs-running greeter-theme-sync; do printf '#!/bin/sh\nexit 0\n' >"$h/.local/bin/$c"; done
# (the downloads noted with the network's state as they run)
printf '#!/bin/sh\necho "$1 $(cat %q)" >>%q\nexit 0\n' "$t/net" "$t/downloads" >"$sb/flatpak"
cp "$sb/flatpak" "$h/.local/bin/flatpak-bundle-update"
printf '#!/bin/sh\n[ "$1 $2" = "networking connectivity" ] && { cat %q; exit 0; }\necho disconnected\n' "$t/net" >"$sb/nmcli"
# (each notification: its options and text on a line, an id printed for -p)
printf '#!/bin/sh\necho "$*" >>%q\nfor a; do [ "$a" = -p ] && echo 7; done\nexit 0\n' "$t/notes" >"$sb/notify-send"
printf '#!/bin/sh\necho "(\x27:1.5\x27,)"\n' >"$sb/gdbus"
printf '#!/bin/sh\n[ -e %q ]\n' "$t/lw-open" >"$sb/pgrep"
chmod +x "$sb"/* "$h"/.local/bin/*
st=$h/.local/state/agros
run() { env -i HOME="$h" PATH="$sb:/usr/bin" ONLINE_WAIT=${1:-20} ONLINE_POLL=1 LIBREWOLF_WAIT=20 bash "$h/.local/bin/agros-welcome" >/dev/null 2>&1 </dev/null || true; }
reset() { rm -rf "$st" "$t/notes" "$t/downloads" "$t/lw-open"; }

# Online: the setup said as it starts (low urgency), then replaced by "AgrOS is ready"
echo full >"$t/net"
run
setup=$(grep -m1 "Setting up your apps" "$t/notes") || fail "no notification as the setup starts: $(cat "$t/notes")"
[[ $setup == *"-u low"* ]] || fail "the setup's notification isn't low urgency: $setup"
ready=$(grep "AgrOS is ready" "$t/notes") || fail "the end of the setup not said: $(cat "$t/notes")"
[[ $ready == *"-r 7"* ]] || fail "AgrOS is ready didn't replace the setup's notification: $ready"
[[ -e $st/done ]] || fail "test setup: not all steps done"
# ...and said nothing more at a later login that only makes the offer again
rm -f "$t/notes" "$st/offered"; run
! grep -qs "Setting up\|AgrOS is ready" "$t/notes" || fail "setup said again with nothing left to set up: $(cat "$t/notes")"

echo "ok welcome-progress"
