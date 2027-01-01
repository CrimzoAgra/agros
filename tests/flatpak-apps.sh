#!/usr/bin/env bash
# flatpak-apps: the everyday apps installed as Flatpaks, system-wide where Flatpak lets the user (else for that user),
# each once (one removed later not again); the settings of the package each replaces carried over right after it's
# installed (folders, and dconf's into its settings file), never over any it has; one you have already marked done; one
# installed for you alone moved system-wide; Caelestia's GTK colours and theme given to Flatpaks; one that failed tried
# again at the next run, said, exit 1. agros-welcome runs it, and flatpak-apps.service at login; agros-desktop no longer
# brings the packages, and the update takes them away; Ctrl+Shift+Esc opens Task Manager by its menu entry
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
grep -q '"$helpers/flatpak-apps"' "$here/.local/bin/agros-welcome" || fail "agros-welcome doesn't run flatpak-apps"
grep -q 'flatpak-apps.service' "$here/packages/agros-scripts/PKGBUILD" || fail "flatpak-apps.service not installed"
for p in libreoffice-fresh obsidian qbittorrent gnome-calculator gthumb mission-center bazaar goverlay; do
    grep -qE "^\s+.*\b$p\b" <(grep -v '^\s*#' "$here/packages/agros-desktop/PKGBUILD") && fail "agros-desktop still brings $p"
    grep -qx "$p" "$here/packages/agros-system/agros-retired" || fail "$p not on the retired list (an update leaves the package)"
done
# (Steam: its Flatpak; steam-devices, the controllers' rules, still the system's: Flathub's needs them too)
deps=$(grep -v '^\s*#' "$here/packages/agros-desktop/PKGBUILD")
grep -qE '(^|\s)steam(\s|$)' <<<"$deps" && fail "agros-desktop still brings Steam's package"
grep -qE '(^|\s)steam-devices(\s|$)' <<<"$deps" || fail "agros-desktop no longer brings steam-devices"
grep -qx steam "$here/packages/agros-system/agros-retired" || fail "steam not on the retired list"
grep -q 'app-launch gtk-launch io.missioncenter.MissionCenter' "$here/.config/caelestia/user/keys.lua" ||
    fail "Task Manager started by a command its Flatpak hasn't"
h=$t/home sb=$t/bin
mkdir -p "$sb" "$h/.config/libreoffice/4/user" "$h/.config/qBittorrent" "$h/.local/share/qBittorrent/BT_backup" "$h/.config/obsidian"
echo profile >"$h/.config/libreoffice/4/user/registrymodifications.xcu"
echo torrents >"$h/.local/share/qBittorrent/BT_backup/a.torrent"; echo conf >"$h/.config/qBittorrent/qBittorrent.conf"
echo mine >"$h/.config/obsidian/obsidian.json"
# (Equibop's: its login, Caelestia's theme for it and one of your own beside it)
mkdir -p "$h/.config/equibop/sessionData" "$h/.config/equibop/themes" "$h/.config/equibop/settings"
echo token >"$h/.config/equibop/sessionData/login"; echo caelestia >"$h/.config/equibop/themes/caelestia.theme.css"
echo mine >"$h/.config/equibop/themes/mine.css"; echo '{"x": 1}' >"$h/.config/equibop/settings/settings.json"
# (your defaults, the dock's pins and the menu's favourites naming the packages' entries)
mkdir -p "$h/.config/quickshell/sidedock" "$h/.config/caelestia"
printf '[Default Applications]\ntext/html=librewolf.desktop;firefox.desktop;\napplication/pdf=libreoffice-draw.desktop;\n' >"$h/.config/mimeapps.list"
echo '["thunar", "obsidian", "localsend"]' >"$h/.config/quickshell/sidedock/pins.json"
echo '{"launcher": {"favouriteApps": ["libreoffice-writer", "^foot$"]}, "z": 1}' >"$h/.config/caelestia/shell.json"
# (LibreWolf's profiles, its real one claimed by the package's install, the default an empty one; AgrOS's overrides
# beside them; the Flatpak's folder for them there, empty, as Flatpak makes it)
lwn=$h/.config/librewolf/librewolf; mkdir -p "$lwn/abc.default-release" "$lwn/zzz.default" "$h/.var/app/io.gitlab.librewolf-community/.librewolf"
echo 'user_pref("x", 1);' >"$lwn/abc.default-release/prefs.js"; echo cfg1 >"$lwn/librewolf.overrides.cfg"
printf '[Profile0]\nName=default-release\nIsRelative=1\nPath=abc.default-release\n\n[Install6C1CE26D3274EA5B]\nDefault=abc.default-release\nLocked=1\n\n[Profile1]\nName=default\nIsRelative=1\nPath=zzz.default\nDefault=1\n' >"$lwn/profiles.ini"
printf '[6C1CE26D3274EA5B]\nDefault=abc.default-release\nLocked=1\n' >"$lwn/installs.ini"
# (the system's Steam's folders: its games and login, its links and registry)
mkdir -p "$h/.local/share/Steam/steamapps" "$h/.steam" && echo game >"$h/.local/share/Steam/steamapps/a.acf" && echo reg >"$h/.steam/registry.vdf"
# (Proton VPN started at login, opened normally: its package's autostart entry)
mkdir -p "$h/.config/autostart"
printf '[Desktop Entry]\nX-AgrOS-Startup=true\nX-AgrOS-Startup-Mode=normal\nName=Proton VPN\nExec=protonvpn-app\nTryExec=protonvpn-app\nIcon=x\n' \
    >"$h/.config/autostart/proton.vpn.app.gtk.desktop"
# (Obsidian's Flatpak has settings of its own already: kept)
mkdir -p "$h/.var/app/md.obsidian.Obsidian/config/obsidian" && echo flat >"$h/.var/app/md.obsidian.Obsidian/config/obsidian/obsidian.json"
# (the Flatpaks' files, by flatpak info --show-location: Chromium-based ones (a resources.pak) whose launcher reads a
# flags file, Spotify's and Obsidian's, and Proton Pass's, which reads none; mpv's, not Chromium's)
mkapp() {  # <id> <command> <launcher's text> [chromium]
    mkdir -p "$t/loc/$1/files/bin"; echo "command=$2" >"$t/loc/$1/metadata"; printf '%s\n' "$3" >"$t/loc/$1/files/bin/$2"
    [[ -z ${4:-} ]] || : >"$t/loc/$1/files/resources.pak"
}
mkapp com.spotify.Client spotify 'grep -v "^#" "${XDG_CONFIG_HOME}/spotify-flags.conf"' 1
mkapp md.obsidian.Obsidian obsidian.sh 'export OBSIDIAN_USER_ARGS_FILE="${XDG_CONFIG_HOME}/obsidian/user-flags.conf"' 1
mkapp me.proton.Pass start-proton-pass 'zypak-wrapper "/app/proton-pass/Proton Pass" "$@"' 1
mkapp io.mpv.Mpv mpv 'cat "$XDG_CONFIG_HOME/mpv-flags.conf"'
# (flatpak: installed in $t/installed-system and -user; NO_SYSTEM: system-wide refused; FAIL_ID fails its install;
# OFFLINE: no network, remote-add fails; HAVE_REMOTE: Flathub's remote there already; every call noted. dconf: Task
# Manager's settings)
cat >"$sb/flatpak" <<S
#!/bin/sh
echo "\$*" >>"$t/calls"
last=\$(eval echo \\\${\$#})
case "\$1 \$2" in
"remote-add --system") [ -z "\${NO_SYSTEM:-}" ] && [ -z "\${OFFLINE:-}" ] ;;
"remote-add --user") [ -z "\${OFFLINE:-}" ] ;;
"remotes --system"|"remotes --user") [ -z "\${HAVE_REMOTE:-}" ] || echo flathub ;;
"list --app") cat "$t/installed-system" "$t/installed-user" 2>/dev/null ;;
"info --show-location") echo "$t/loc/\$3" ;;
"list --system") cat "$t/runtimes-system" 2>/dev/null ;;
"list --user") cat "$t/runtimes-user" 2>/dev/null ;;
"info --system") grep -qx "\$3" "$t/installed-system" 2>/dev/null ;;
"info --user") grep -qx "\$3" "$t/installed-user" 2>/dev/null ;;
info*) grep -qx "\$2" "$t/installed-system" "$t/installed-user" 2>/dev/null ;;
"install --system"|"install --user") [ "\$last" = "\${FAIL_ID:-}" ] && exit 1; echo "\$last" >>"$t/installed-\${2#--}" ;;
"uninstall --user") [ ! -e "$t/installed-user" ] || sed -i "/^\$last\\$/d" "$t/installed-user" ;;
"uninstall --system") sed -i "/^\$last\\$/d" "$t/installed-system" ;;
esac
S
cat >"$sb/dconf" <<'S'
#!/bin/sh
case "$2" in
/io/missioncenter/MissionCenter/) printf "[/]\nupdate-speed=2\n" ;;
esac
S
printf '#!/bin/sh\nprintf "%%s|" "$@" >>%q; echo >>%q\n' "$t/notes" "$t/notes" >"$sb/notify-send"
# (an administrator, wheel, as on the machine that makes the system-wide installs; NO_WHEEL: a standard account)
printf '#!/bin/sh\n[ -n "${NO_WHEEL:-}" ] && echo users || echo "users wheel"\n' >"$sb/id"
printf '#!/bin/sh\nexit 1\n' >"$sb/pgrep"  # (no LibreWolf open: not this machine's)
chmod +x "$sb"/*
echo com.saivert.pwvucontrol >"$t/installed-system" # (one you have already)
echo io.mpv.Mpv >"$t/installed-user" # (one installed for you alone: moved system-wide)
# (run from a copy, beside json-edit and a stand-in dots-settings, which changes the real home whatever $HOME says:
# its calls noted, startup-add writing the entry)
lib=$t/lib; mkdir -p "$lib"; cp "$here/.local/bin/flatpak-apps" "$here/.local/bin/json-edit" "$lib/"
printf '#!/bin/sh\necho "$*" >>%q\n[ "$1" = startup-add ] && printf "[Desktop Entry]\\nExec=protonvpn-open\\n" >"$XDG_CONFIG_HOME/autostart/$2"\nexit 0\n' \
    "$t/settings-calls" >"$lib/dots-settings"; chmod +x "$lib/dots-settings"
# (game-hdr beside it: its calls noted)
printf '#!/bin/sh\necho "$*" >>%q\n' "$t/game-hdr-calls" >"$lib/game-hdr"; chmod +x "$lib/game-hdr"
fa() { HOME=$h XDG_CONFIG_HOME=$h/.config XDG_DATA_HOME=$h/.local/share XDG_STATE_HOME=$h/.local/state PATH=$sb:$PATH \
    FAIL_ID=${FAIL_ID:-} NO_SYSTEM=${NO_SYSTEM:-} NO_WHEEL=${NO_WHEEL:-} OFFLINE=${OFFLINE:-} HAVE_REMOTE=${HAVE_REMOTE:-} \
    "$lib/flatpak-apps"; }
FAIL_ID=com.github.Matoking.protontricks fa && fail "a failed install not said by its exit"
v=$h/.var/app
[[ $(cat "$v/org.libreoffice.LibreOffice/config/libreoffice/4/user/registrymodifications.xcu") == profile ]] ||
    fail "LibreOffice's profile not carried over"
[[ $(cat "$v/org.qbittorrent.qBittorrent/data/qBittorrent/BT_backup/a.torrent") == torrents &&
    $(cat "$v/org.qbittorrent.qBittorrent/config/qBittorrent/qBittorrent.conf") == conf ]] || fail "qBittorrent's torrents or settings not carried over"
[[ $(cat "$v/md.obsidian.Obsidian/config/obsidian/obsidian.json") == flat ]] || fail "a Flatpak's own settings replaced by the package's"
[[ $(cat "$h/.config/libreoffice/4/user/registrymodifications.xcu") == profile ]] || fail "the package's settings not left where they were"
[[ $(cat "$v/io.missioncenter.MissionCenter/config/glib-2.0/settings/keyfile") == $'[io/missioncenter/MissionCenter]\nupdate-speed=2' ]] ||
    fail "dconf settings not carried over into the Flatpaks' settings files: $(cat "$v"/*/config/glib-2.0/settings/keyfile 2>&1)"
grep -qx org.libreoffice.LibreOffice "$t/installed-system" && ! grep -q . "$t/installed-user" && grep -qx io.mpv.Mpv "$t/installed-system" ||
    fail "not installed system-wide, or one for you alone not moved: $(cat "$t/installed-system") / $(cat "$t/installed-user")"
grep -qx 'text/html=io.gitlab.librewolf-community.desktop;firefox.desktop;' "$h/.config/mimeapps.list" &&
    grep -qx 'application/pdf=org.libreoffice.LibreOffice.draw.desktop;' "$h/.config/mimeapps.list" ||
    fail "your defaults not moved to the Flatpaks' entries: $(cat "$h/.config/mimeapps.list")"
[[ $(jq -c . "$h/.config/quickshell/sidedock/pins.json") == '["thunar","md.obsidian.Obsidian","org.localsend.localsend_app"]' &&
    $(jq -c . "$h/.config/caelestia/shell.json") == '{"launcher":{"favouriteApps":["org.libreoffice.LibreOffice.writer","^foot$"]},"z":1}' ]] ||
    fail "the dock's pins or the menu's favourites not moved: $(cat "$h/.config/quickshell/sidedock/pins.json" "$h/.config/caelestia/shell.json")"
# Epic's Flatpak: its games set up through game-hdr (HDR, the latest GE-Proton)
grep -qx -- --epic "$t/game-hdr-calls" || fail "the Epic Flatpak not set up through game-hdr --epic"
# Steam: its folders moved (not copied: its games) where Flathub's keeps them
st=$v/com.valvesoftware.Steam
[[ $(cat "$st/.local/share/Steam/steamapps/a.acf" 2>/dev/null) == game && $(cat "$st/.steam/registry.vdf" 2>/dev/null) == reg &&
    ! -e $h/.steam ]] || fail "Steam's folders not moved into its Flatpak's: $(ls -A "$h" "$st" 2>&1)"
# ...~/.local/share/Steam a link to it (Lutris's and umu's Protons, in its compatibilitytools.d, shared with it)
[[ $(readlink "$h/.local/share/Steam") == "$st/.local/share/Steam" ]] || fail "the home's .local/share/Steam not a link to Flathub's Steam's"
# ...and its overlay's Vulkan layer listed in its home (Steam can't in there: a game then ran its overlay library
# without the layer, each input holding a frame 50 ms after 40 minutes), 64- and 32-bit; one already there kept (checked after the runs below)
for a in "x86_64 64" "i386 32"; do
    python3 - "$st/.local/share/vulkan/implicit_layer.d/steamoverlay_${a% *}.json" "${a#* }" "$h" <<'EOF' || fail "Steam's overlay layer (${a% *}) not listed in its Flatpak's home"
import json, sys
layer = json.load(open(sys.argv[1]))["layer"]
assert layer["name"] == f"VK_LAYER_VALVE_steam_overlay_{sys.argv[2]}", layer
assert layer["library_path"] == f"{sys.argv[3]}/.local/share/Steam/steamrt{sys.argv[2]}/steamoverlayvulkanlayer.so", layer
assert layer["enable_environment"] == {"ENABLE_VK_LAYER_VALVE_steam_overlay_1": "1"}, layer
EOF
done
echo own >"$st/.local/share/vulkan/implicit_layer.d/steamoverlay_i386.json"
# Equibop: its login carried over; its themes folder an empty one, where Flatpak mounts the one Caelestia writes (yours,
# copied over with the rest, moved into that one), readable in its sandbox, with the keyring; Caelestia's theme turned
# on in its settings
e=$v/org.equicord.equibop/config/equibop
[[ $(cat "$e/sessionData/login") == token && -d $e/themes && ! -L $e/themes && -z $(ls -A "$e/themes") &&
    -f $h/.config/equibop/themes/mine.css ]] || fail "Equibop's login or themes not carried over: $(ls -la "$e" "$e/themes" 2>&1)"
[[ $(jq -c . "$e/settings/settings.json") == '{"x":1,"enabledThemes":["caelestia.theme.css"]}' ]] ||
    fail "Caelestia's theme not turned on in Equibop: $(cat "$e/settings/settings.json")"
grep -q -- 'override --user --filesystem=xdg-config/equibop/themes:ro --talk-name=org.freedesktop.secrets org.equicord.equibop' "$t/calls" ||
    fail "Equibop's Flatpak can't read its theme or the keyring"
# LibreWolf: its profiles in the Flatpak's folder (empty there: none of its own), the package install's claim on its
# profile the Flatpak install's (its hash, the same everywhere), in both lists; AgrOS's overrides with them
lwf=$v/io.gitlab.librewolf-community/.librewolf
[[ $(cat "$lwf/abc.default-release/prefs.js" 2>/dev/null) == 'user_pref("x", 1);' &&
    $(grep -A1 '^\[AA67A15BF0F93AE3\]' "$lwf/installs.ini") == $'[AA67A15BF0F93AE3]\nDefault=abc.default-release' ]] &&
    [[ $(grep -c '^\[Install' "$lwf/profiles.ini") == 1 && $(grep -A1 '^\[InstallAA67A15BF0F93AE3\]' "$lwf/profiles.ini") == $'[InstallAA67A15BF0F93AE3]\nDefault=abc.default-release' ]] && [[ $(python3 -I -c 'import configparser,sys; c=configparser.RawConfigParser(); c.read(sys.argv[1]); print(*[c[s]["Path"] for s in c.sections() if c[s].get("Default") == "1"])' "$lwf/profiles.ini") == abc.default-release ]] &&
    [[ $(cat "$lwf/librewolf.overrides.cfg") == cfg1 ]] || fail "LibreWolf's profile not carried over as the Flatpak's: $(ls -A "$lwf"; cat "$lwf/profiles.ini")"
[[ $(cat "$lwn/installs.ini") == *abc.default-release* ]] || fail "the package's own profiles changed"
# Chromium's colour management off (washed out in HDR) in the flags file each Chromium-based Flatpak's launcher reads;
# none written for one that reads none (app-names: its menu entry), nor for an app that isn't Chromium's
fl=--disable-features=WaylandWpColorManagerV1
[[ $(cat "$v/com.spotify.Client/config/spotify-flags.conf" 2>/dev/null) == "$fl" &&
    $(cat "$v/md.obsidian.Obsidian/config/obsidian/user-flags.conf" 2>/dev/null) == "$fl" ]] ||
    fail "Chromium's flag not in Spotify's or Obsidian's flags file: $(cat "$v"/*/config/*flags.conf "$v"/*/config/*/*flags.conf 2>&1)"
[[ -z $(find "$v/me.proton.Pass" "$v/io.mpv.Mpv" -name '*flags.conf' 2>/dev/null) ]] || fail "a flags file written for an app that doesn't read one"
# Proton VPN: started at login as its Flatpak, opened normally as before; the package's entry gone
a=$h/.config/autostart
[[ ! -e $a/proton.vpn.app.gtk.desktop && -f $a/com.protonvpn.www.desktop &&
    $(cat "$t/settings-calls") == $'startup-add com.protonvpn.www.desktop\nset autostart.com.protonvpn.www "normal"' ]] ||
    fail "Proton VPN's start at login not moved to its Flatpak: $(cat "$t/settings-calls"; ls "$a")"
done_file=$h/.local/state/agros/flatpak-apps
grep -qx org.libreoffice.LibreOffice "$done_file" && grep -qx com.saivert.pwvucontrol "$done_file" && ! grep -qx com.github.Matoking.protontricks "$done_file" ||
    fail "the apps done not noted, or a failed one noted: $(cat "$done_file")"
grep -q '^install .*com.saivert.pwvucontrol$' "$t/calls" && fail "one you had already installed again"
grep -q -- '--filesystem=xdg-config/gtk-3.0:ro --filesystem=xdg-config/gtk-4.0:ro' "$t/calls" && grep -q 'install .*org.gtk.Gtk3theme.adw-gtk3-dark' "$t/calls" ||
    fail "Flatpaks not given Caelestia's GTK colours and theme: $(cat "$t/calls")"
grep -q "Some apps didn't move to Flatpaks|Protontricks: tried again" "$t/notes" || fail "a failed one not said: $(cat "$t/notes")"
# Again: only the failed one; one you removed since (LibreOffice) not put back; then nothing at all, nothing said; AgrOS's
# LibreWolf overrides, changed by an update, copied over again
sed -i '/^org.libreoffice.LibreOffice$/d' "$t/installed-system"; : >"$t/calls"; : >"$t/notes"
fa || fail "the second run failed"
[[ $(grep -c '^install .*flathub org\.\|^install .*flathub io\.\|^install .*flathub com\.\|^install .*flathub md\.\|^install .*flathub me\.' "$t/calls") == 1 ]] &&
    grep -q 'flathub com.github.Matoking.protontricks$' "$t/calls" || fail "not only the failed one installed again (one you removed put back?): $(grep '^install' "$t/calls")"
: >"$t/calls"; : >"$t/notes"; fa || fail "a run with nothing to do failed"
! grep -q '^install .*flathub [a-z]*\.[a-z]' "$t/calls" || [[ $(grep '^install' "$t/calls") == *Gtk3theme* ]] || fail "something installed with nothing to do"
[[ ! -s $t/notes ]] || fail "something said with nothing to do: $(cat "$t/notes")"
echo --mine >"$v/com.spotify.Client/config/spotify-flags.conf"
echo cfg2 >"$lwn/librewolf.overrides.cfg"; fa || fail "a run with nothing to install failed"
[[ $(cat "$v/com.spotify.Client/config/spotify-flags.conf") == $'--mine\n--disable-features=WaylandWpColorManagerV1' ]] ||
    fail "Spotify's flags, yours there, not kept with AgrOS's: $(cat "$v/com.spotify.Client/config/spotify-flags.conf")"
[[ $(cat "$lwf/librewolf.overrides.cfg") == cfg2 ]] || fail "AgrOS's changed LibreWolf overrides not where its Flatpak reads them"
# The apps AgrOS's own replaced (GNOME's, VLC, gThumb): the ones this installed taken away, once; one you installed
# yourself kept
printf '%s\n' org.gnome.Maps org.videolan.VLC >>"$done_file"
printf '%s\n' org.gnome.Maps org.gnome.Weather org.videolan.VLC org.gnome.gThumb >>"$t/installed-system"; : >"$t/calls"
fa || fail "a run taking the replaced apps away failed"
grep -qx 'uninstall --system -y --noninteractive org.gnome.Maps' "$t/calls" && ! grep -qx org.gnome.Maps "$t/installed-system" &&
    ! grep -qx org.videolan.VLC "$t/installed-system" && grep -qx org.gnome.Maps "$done_file" && grep -qx org.videolan.VLC "$done_file" &&
    grep -qx org.gnome.Weather "$t/installed-system" && grep -qx org.gnome.gThumb "$t/installed-system" ||
    fail "Maps and VLC (AgrOS's) not taken away or off the done list (the run before the update installed them again), or Weather and gThumb (yours) taken: $(grep uninstall "$t/calls"), $(cat "$t/installed-system")"
# ...once: Maps installed again by you stays
echo org.gnome.Maps >>"$t/installed-system"; : >"$t/calls"
fa || fail "a run after the replaced apps were taken away failed"
! grep -q '^uninstall' "$t/calls" && grep -qx org.gnome.Maps "$t/installed-system" || fail "Maps, installed again by you, taken away again"
# LibreWolf open (its package): not installed nor its profile copied, at the next login instead
rm -f "$done_file" "$t/installed-system" "$t/installed-user"; : >"$t/calls"
printf '#!/bin/sh\n[ "$*" = "-u %s -x librewolf" ]\n' "$UID" >"$sb/pgrep"; chmod +x "$sb/pgrep"
fa || true
! grep -q 'flathub io.gitlab.librewolf-community$' "$t/calls" && ! grep -qx io.gitlab.librewolf-community "$done_file" ||
    fail "LibreWolf's profile copied while it's open"
# Steam open: not installed, its folders not moved (Flathub's would open in its place, fresh), at the next login
# instead; then moved
rm -f "$done_file" "$t/installed-system" "$t/installed-user"; : >"$t/calls"
rm "$h/.local/share/Steam" && mv "$st/.local/share/Steam" "$h/.local/share/Steam"
printf '#!/bin/sh\n[ "$*" = "-u %s -x steam" ]\n' "$UID" >"$sb/pgrep"; chmod +x "$sb/pgrep"
fa || true
! grep -q 'flathub com.valvesoftware.Steam$' "$t/calls" && [[ -d $h/.local/share/Steam ]] || fail "Steam installed or moved while it's open"
printf '#!/bin/sh\nexit 1\n' >"$sb/pgrep"
fa || true
grep -q 'flathub com.valvesoftware.Steam$' "$t/calls" && [[ -L $h/.local/share/Steam && -d $st/.local/share/Steam/steamapps ]] ||
    fail "Steam closed again: not installed and moved at the next run"
# A runtime installed for you that's system-wide too (the same ref): yours taken away, one an app of yours needs too
# (the system's is the same); one only you have kept
printf '%s\n' org.gnome.Platform/x86_64/50 org.freedesktop.Platform.GL.default/x86_64/26.08 >"$t/runtimes-system"
printf '%s\n' org.gnome.Platform/x86_64/50 org.freedesktop.Platform.GL.default/x86_64/26.08 org.kde.Platform/x86_64/6.9 >"$t/runtimes-user"
: >"$t/calls"; fa || fail "a run with runtimes installed twice failed"
grep -qx -- 'uninstall --user -y --noninteractive --force-remove -- org.gnome.Platform/x86_64/50 org.freedesktop.Platform.GL.default/x86_64/26.08' "$t/calls" ||
    fail "the runtimes installed for you and system-wide not taken away (or one only you have taken): $(grep uninstall "$t/calls")"
rm -f "$t/runtimes-system" "$t/runtimes-user"
# A standard account (system-wide refused): installed for that user
rm -f "$done_file" "$t/installed-system" "$t/installed-user"; : >"$t/calls"
NO_WHEEL=1 fa || fail "a standard account's run failed"
grep -qx io.mpv.Mpv "$t/installed-user" && [[ ! -s $t/installed-system ]] || fail "a standard account's apps not installed for it alone"
[[ $(cat "$st/.local/share/vulkan/implicit_layer.d/steamoverlay_i386.json") == own ]] || fail "Steam's overlay layer file, already there, overwritten by a later run"
# A login before the network is up (Proton VPN's kill switch), Flathub's remote there already: not added again (its
# download failed, and the run stopped), the apps system-wide as before
rm -f "$done_file" "$t/installed-system" "$t/installed-user"; : >"$t/calls"
OFFLINE=1 HAVE_REMOTE=1 fa || fail "a run before the network was up stopped, Flathub's remote there all along"
! grep -q '^remote-add' "$t/calls" && grep -qx io.mpv.Mpv "$t/installed-system" ||
    fail "Flathub's remote added again when there, or the apps not system-wide: $(grep -E '^(remote|install)' "$t/calls" | head -3)"
echo "ok flatpak-apps"
