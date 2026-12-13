#!/usr/bin/env bash
# flatpak-apps on a standard account (not in wheel) of a PC whose system-wide Flathub remote is there already (the
# admin's run added it): "remote-add --system --if-not-exists" succeeds without asking anything (the remote exists),
# yet a system-wide install needs an administrator (Flatpak's polkit rule: wheel only). An app not system-wide yet
# (the admin hasn't logged in since the update) must be installed for that user, not fail at every login
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
h=$t/home sb=$t/bin lib=$t/lib
mkdir -p "$sb" "$lib" "$h"
# (everything system-wide already but VLC, new in this update)
sed -n 's/^    "\([^|"]*\)|.*/\1/p' "$here/.local/bin/flatpak-apps" | grep -vx org.videolan.VLC >"$t/installed-system"
printf 'org.gtk.Gtk3theme.adw-gtk3-dark\norg.gtk.Gtk3theme.adw-gtk3\n' >>"$t/installed-system"
: >"$t/installed-user"
cat >"$sb/flatpak" <<S
#!/bin/sh
for a; do :; done
case "\$1 \$2" in
"remote-add --system") exit 0 ;;  # (--if-not-exists: the remote is there, nothing to do, nothing asked)
"install --system") exit 1 ;;     # (polkit: not an administrator)
"install --user") echo "\$a" >>"$t/installed-user" ;;
"info --system") grep -qx "\$a" "$t/installed-system" ;;
"info --user") grep -qx "\$a" "$t/installed-user" ;;
info*) grep -qx "\$a" "$t/installed-system" "$t/installed-user" ;;
"list --app") cat "$t/installed-system" "$t/installed-user" ;;
*) exit 0 ;;
esac
S
printf '#!/bin/sh\necho users\n' >"$sb/id"  # (not an administrator: no wheel)
printf '#!/bin/sh\nexit 0\n' >"$sb/notify-send"
printf '#!/bin/sh\nexit 1\n' >"$sb/pgrep"
printf '#!/bin/sh\nexit 0\n' >"$sb/dconf"
chmod +x "$sb"/*
cp "$here/.local/bin/flatpak-apps" "$here/.local/bin/json-edit" "$lib/"
printf '#!/bin/sh\nexit 0\n' >"$lib/dots-settings"; printf '#!/bin/sh\nexit 0\n' >"$lib/game-hdr"; chmod +x "$lib"/*
rc=0
HOME=$h XDG_CONFIG_HOME=$h/.config XDG_DATA_HOME=$h/.local/share XDG_STATE_HOME=$h/.local/state PATH=$sb:$PATH \
    "$lib/flatpak-apps" || rc=$?
grep -qx org.videolan.VLC "$t/installed-user" && ((rc == 0)) ||
    fail "a standard account's new app not installed for it (exit $rc; for the user: $(tr '\n' ' ' <"$t/installed-user"))"
echo "ok flatpak-standard-user"
