#!/usr/bin/env bash
# tray-keeper's Spotify running only when it's yours: with several users logged in, another's Spotify (pgrep sees every
# user's) read as yours had your next Spotify window sent to the silent workspace when the tray went away
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin"
# pgrep: a Spotify of $SPOTIFY_UID's running (another user's unless it's this one's)
# shellcheck disable=SC2016  # (expanded by the stand-in)
printf '#!/bin/bash\necho "$*" >>%s/pgrep\n[[ " $* " == *" com.spotify.Client "* ]] || exit 1\nif [[ " $* " == *" -u "* ]]; then [[ " $* " == *" -u $SPOTIFY_UID "* ]]; fi\n' \
    "$t" >"$t/bin/pgrep"
chmod +x "$t/bin/pgrep"
# running(): the module loaded with Gio and GLib stand-ins (no D-Bus here), what it says printed
check() {
    PATH=$t/bin:$PATH SPOTIFY_UID=$1 python3 -I - "$here/.local/bin/tray-keeper" <<'P'
import importlib.machinery, importlib.util, sys, types
repo = types.ModuleType("gi.repository")
repo.Gio, repo.GLib = types.SimpleNamespace(), types.SimpleNamespace(MainLoop=lambda: None)
sys.modules["gi"], sys.modules["gi.repository"] = types.ModuleType("gi"), repo
loader = importlib.machinery.SourceFileLoader("tk", sys.argv[1])
tk = importlib.util.module_from_spec(importlib.util.spec_from_loader("tk", loader))
loader.exec_module(tk)
print(tk.running())
P
}
[[ $(check "$(id -u)") == True ]] || fail "your own Spotify not seen running: $(cat "$t/pgrep")"
[[ $(check 99999) == False ]] || fail "another user's Spotify read as yours: $(cat "$t/pgrep")"
# The tray back: the icons of apps that don't re-add them re-registered, a Flatpak's (its own id's name: Proton VPN's)
# as well as the others'; nothing else on the bus
out=$(python3 -I - "$here/.local/bin/tray-keeper" <<'P'
import importlib.machinery, importlib.util, sys, types
repo = types.ModuleType("gi.repository")
repo.Gio = types.SimpleNamespace(DBusCallFlags=types.SimpleNamespace(NONE=0))
repo.GLib = types.SimpleNamespace(MainLoop=lambda: None, VariantType=lambda t: t, Variant=lambda t, v: v, Error=Exception)
sys.modules["gi"], sys.modules["gi.repository"] = types.ModuleType("gi"), repo
loader = importlib.machinery.SourceFileLoader("tk", sys.argv[1])
tk = importlib.util.module_from_spec(importlib.util.spec_from_loader("tk", loader))
loader.exec_module(tk)
class Bus:
    def call_sync(self, name, path, iface, method, args, *rest):
        if method == "ListNames":
            return types.SimpleNamespace(unpack=lambda: (["org.kde.StatusNotifierItem-5-1", "com.protonvpn.www.StatusNotifierItem-2",
                                                          "proton.vpn.app.gtk", ":1.42", "org.freedesktop.Notifications"],))
        print(args[0])
tk.tray_appeared(Bus())
P
)
[[ $out == $'org.kde.StatusNotifierItem-5-1\ncom.protonvpn.www.StatusNotifierItem-2' ]] || fail "the tray's icons not re-registered as they should be: $out"
echo "ok tray-keeper"
