#!/usr/bin/env bash
# XWayland's primary screen: the Settings app's main screen, else the one with workspace 1; nothing outside Hyprland
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin" "$t/home/.config/dots"
cat >"$t/bin/hyprctl" <<'EOF'
#!/bin/sh
case $2 in
monitors) echo '[{"name":"DP-1","description":"X Big 1"},{"name":"HDMI-A-1","description":"Y Small 2"}]' ;;
workspaces) echo '[{"id":1,"monitor":"HDMI-A-1"},{"id":11,"monitor":"DP-1"}]' ;;
esac
EOF
# (xrandr: the screens XWayland knows listed, none while $XR_NONE; every other call noted)
printf '#!/bin/sh\nif [ "$1" = --listmonitors ]; then [ -n "$XR_NONE" ] || printf "Monitors: 2\\n 0: +DP-1 1/1x1/1+0+0  DP-1\\n 1: +HDMI-A-1 1/1x1/1+0+0  HDMI-A-1\\n"; exit 0; fi\necho "$*" >>"%s/xrandr"\n' "$t" >"$t/bin/xrandr"
chmod +x "$t/bin/hyprctl" "$t/bin/xrandr"
run() { : >"$t/xrandr"; HOME=$t/home PATH=$t/bin:$PATH "$here/.local/bin/xwayland-primary"; cat "$t/xrandr"; }
[[ $(run) == "--output HDMI-A-1 --primary" ]] || fail "no main screen set: not the one with workspace 1: $(run)"
echo '{"screens.main":"X Big 1"}' >"$t/home/.config/dots/settings.json"
[[ $(run) == "--output DP-1 --primary" ]] || fail "the Settings app's main screen not primary: $(run)"
# A screen XWayland doesn't know yet (just plugged in): not taken as set (xrandr says yes to it, a warning only), asked
# again until it's there
[[ -z $(XR_NONE=1 run) ]] || fail "set on a screen XWayland didn't know yet: $(XR_NONE=1 run)"
printf '#!/bin/sh\nexit 1\n' >"$t/bin/hyprctl"
[[ -z $(run) ]] || fail "outside Hyprland it still set one: $(run)"
echo "ok xwayland-primary"
