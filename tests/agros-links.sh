#!/usr/bin/env bash
# agros-links: a config file, launcher entry, LibreWolf setting or wallpaper new in /etc/skel reaches an existing home once (inside a folder the user already has too),
# never over the user's own, and one the user deleted doesn't come back. One an update changed replaces the user's while
# it's a version AgrOS shipped (never edited), else is put beside it as .agros-new and said once (again if that
# notification failed); the user's own
# settings (not in skel-versions) are never touched
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
s=$t/skel/.config h=$t/home/.config
mkdir -p "$t/lib/bin" "$t/lib/share" "$s/fetch" "$s/foot" "$s/librewolf/librewolf" "$h/foot" "$h/librewolf/librewolf/x.default"
echo agros >"$s/fetch/config"; echo agros >"$s/foot/foot.ini"; echo agros >"$s/librewolf/librewolf/librewolf.overrides.cfg"
echo mine >"$h/foot/foot.ini"
# (| cat: waits for its notification in the background too, which writes to the same output. Run from $t/lib/bin: its
# dots-warn is the one beside it)
cp "$here/.local/bin/agros-links" "$here/.local/bin/json-edit" "$t/lib/bin/"
# (pacman -Qq: the packages in $PKGS; flatpak: none. Capri's own app looked for)
mkdir -p "$t/stub"
cat >"$t/stub/pacman" <<'S'
#!/bin/sh
[ "$1" = -Qq ] && { printf '%s\n' $PKGS; exit 0; }
exec /usr/bin/pacman "$@"
S
# (flatpak info: installed, the Flatpaks listed in $t/flatpaks)
printf '#!/bin/sh\n[ "$1" = info ] || exit 0\ngrep -qxF -- "$2" "%s/flatpaks" 2>/dev/null\n' "$t" >"$t/stub/flatpak"
chmod +x "$t/stub/"*
run() {
    PATH=$t/stub:$PATH HOME=$t/home XDG_STATE_HOME=$t/home/.local/state XDG_CACHE_HOME=$t/home/.cache XDG_CONFIG_HOME=$t/home/.config XDG_DATA_HOME=$t/home/.local/share AGROS_PACMAN_DB=$t/pacman \
        AGROS_LIB=$t/lib AGROS_SKEL=$t/skel AGROS_SKEL_VERSIONS=$t/versions "$t/lib/bin/agros-links" | cat
}

run
[[ $(cat "$h/fetch/config") == agros ]] || fail "a new config not copied in"
[[ $(cat "$h/librewolf/librewolf/librewolf.overrides.cfg") == agros ]] || fail "a new file in a folder the user has not copied in"
[[ $(cat "$h/foot/foot.ini") == mine ]] || fail "the user's own config overwritten"

# A launcher entry new in skel reaches the home too, once; Lutris's covers in skel's .local/share don't (lutris-library's)
mkdir -p "$t/skel/.local/share/applications" "$t/skel/.local/share/lutris/coverart"
echo agros >"$t/skel/.local/share/applications/new.desktop"; echo cover >"$t/skel/.local/share/lutris/coverart/x.jpg"
run
[[ $(cat "$t/home/.local/share/applications/new.desktop") == agros ]] || fail "a new launcher entry not copied in"
[[ ! -e $t/home/.local/share/lutris ]] || fail "Lutris's covers copied in by agros-links"
rm "$t/home/.local/share/applications/new.desktop"
# The old entries of the actions now in Settings (accounts, hardware apps, the manual) taken away; one whose command you
# changed kept
a=$t/home/.local/share/applications
printf '[Desktop Entry]\nExec=foot -T "AgrOS: your accounts" bash -c "agros-personal; echo"\n' >"$a/agros-restore-accounts.desktop"
printf '[Desktop Entry]\nExec=gio open https://github.com/CrimzoAgra/agros/blob/main/manual/01-welcome.md\n' >"$a/agros-manual.desktop"
printf '[Desktop Entry]\nExec=my-own-thing\n' >"$a/agros-hardware-apps.desktop"
printf '[Desktop Entry]\nName=Discord\nExec=equibop %%U\n' >"$a/equibop.desktop"
printf '[Desktop Entry]\nName=Proton VPN\nExec=protonvpn-open\n' >"$a/proton.vpn.app.gtk.desktop"
printf '[Desktop Entry]\nExec=foot -T "AgrOS: check my system" bash -c "agros-check && echo ok"\n' >"$a/agros-check.desktop"
run
[[ ! -e $a/agros-restore-accounts.desktop && ! -e $a/agros-manual.desktop && ! -e $a/agros-check.desktop && ! -e $a/equibop.desktop && ! -e $a/proton.vpn.app.gtk.desktop ]] || fail "the old entries of the actions in Settings kept"
grep -q my-own-thing "$a/agros-hardware-apps.desktop" || fail "an entry whose command you changed taken away"
rm "$a/agros-hardware-apps.desktop"

# An account not made from /etc/skel: LibreWolf's settings (agros-welcome applies them, or counts the step done with
# nothing applied) and Caelestia's wallpaper (a link) come in too; yours left as they are
mkdir -p "$t/skel/.local/share/firefox" "$t/skel/Pictures/Wallpapers" "$t/home/Pictures/Wallpapers"
echo agros >"$t/skel/.local/share/firefox/settings.js"; ln -s /etc/xdg/wallpaper.webp "$t/skel/Pictures/Wallpapers/caelestia.webp"
echo agros >"$t/skel/Pictures/Wallpapers/mine.jpg"; echo mine >"$t/home/Pictures/Wallpapers/mine.jpg"
run
[[ $(cat "$t/home/.local/share/firefox/settings.js") == agros ]] || fail "LibreWolf's settings not copied in"
[[ $(readlink "$t/home/Pictures/Wallpapers/caelestia.webp") == /etc/xdg/wallpaper.webp ]] || fail "Caelestia's wallpaper not linked in"
[[ $(cat "$t/home/Pictures/Wallpapers/mine.jpg") == mine ]] || fail "a wallpaper of yours replaced"
rm "$t/home/.local/share/firefox/settings.js"; run
[[ ! -e $t/home/.local/share/firefox/settings.js ]] || fail "LibreWolf's settings, deleted, came back"

rm -rf "$h/fetch"; run
[[ ! -e $h/fetch ]] || fail "a config the user deleted came back"
[[ ! -e $t/home/.local/share/applications/new.desktop ]] || fail "a launcher entry the user deleted came back"

# A copy that failed (its folder couldn't be made: a file in its place, as a full disk fails it) isn't marked as
# offered: it comes at the next login, once it can
mkdir -p "$s/blocked"; echo agros >"$s/blocked/x.conf"; echo file >"$h/blocked"
run 2>/dev/null
rm "$h/blocked"; run
[[ $(cat "$h/blocked/x.conf" 2>/dev/null) == agros ]] || fail "a config whose copy failed never offered again"
[[ ! -L $t/home/.local/share/'*' ]] || fail "an empty share folder linked as a folder named '*'"

# Updates: "old" and "agros" shipped before; the user edited mine.lua; shell.json is the user's (left out of the list)
mkdir -p "$s/caelestia" "$h/caelestia" "$t/skel/.local/share/applications" "$t/home/.local/share/applications"
printf '#!/bin/sh\necho "warned: $*" >>%q\n' "$t/warned" >"$t/lib/bin/dots-warn" && chmod +x "$t/lib/bin/dots-warn"
for f in caelestia/old.lua caelestia/mine.lua caelestia/shell.json; do echo new >"$s/$f"; done
echo new >"$t/skel/.local/share/applications/x.desktop"
echo old >"$h/caelestia/old.lua"; chmod 600 "$h/caelestia/old.lua"; echo old >"$t/home/.local/share/applications/x.desktop"
# (one an earlier run had wrongly offered: gone with the update)
echo stale >"$h/caelestia/old.lua.agros-new"
echo edited >"$h/caelestia/mine.lua"; echo edited >"$h/caelestia/shell.json"
sha() { sha256sum <"$1" | cut -d' ' -f1; }
for v in old agros new; do
    for f in .config/caelestia/old.lua .config/caelestia/mine.lua .local/share/applications/x.desktop; do
        echo "$(echo $v | sha256sum | cut -d' ' -f1)  $f"
    done
done >"$t/versions"
run
[[ $(cat "$h/caelestia/old.lua") == new ]] || fail "a never-edited setting not updated"
[[ $(stat -c %a "$h/caelestia/old.lua") == 600 ]] || fail "an updated setting's mode not kept"
[[ $(cat "$t/home/.local/share/applications/x.desktop") == new ]] || fail "a never-edited launcher entry not updated"
[[ $(cat "$h/caelestia/mine.lua") == edited ]] || fail "an edited setting overwritten"
[[ $(cat "$h/caelestia/mine.lua.agros-new") == new ]] || fail "an edited setting's new version not put beside it"
[[ $(cat "$h/caelestia/shell.json") == edited && ! -e $h/caelestia/shell.json.agros-new ]] || fail "the user's own setting touched"
[[ ! -e $h/caelestia/old.lua.agros-new && ! -e $h/caelestia/old.lua.agros-tmp ]] || fail "an update left a file beside it"
[[ $(grep -c . "$t/warned") == 1 && $(grep -c mine.lua "$t/warned") == 1 ]] || fail "not one notification of the edited setting"

a=$(find "$t/home" -type f -printf '%p %s %T@\n' | sort)
rm "$h/caelestia/mine.lua.agros-new"; run
[[ ! -e $h/caelestia/mine.lua.agros-new && $(grep -c . "$t/warned") == 1 ]] || fail "an edited setting said again"
[[ $(find "$t/home" -type f -printf '%p %s %T@\n' | sort) == "$(grep -v agros-new <<<"$a")" ]] || fail "a second run changed something"

# A notification that never got through (Caelestia never came up): said again at the next login
echo newest >"$s/caelestia/mine.lua"
printf '#!/bin/sh\nexit 1\n' >"$t/lib/bin/dots-warn"; run
printf '#!/bin/sh\necho "warned: $*" >>%q\n' "$t/warned" >"$t/lib/bin/dots-warn"; run
[[ $(grep -c . "$t/warned") == 2 ]] || fail "a notification that failed marked as said"
echo newer >"$s/caelestia/mine.lua"; run
[[ $(cat "$h/caelestia/mine.lua.agros-new") == newer && $(grep -c . "$t/warned") == 3 ]] || fail "a newer version not offered"

# One version offered once: run again, not said a second time
run
[[ $(grep -c . "$t/warned") == 3 ]] || fail "the same new version said twice"
# A newer version still: offered again
echo newest-still >"$s/caelestia/mine.lua"; run
[[ $(cat "$h/caelestia/mine.lua.agros-new") == newest-still && $(grep -c . "$t/warned") == 4 ]] ||
    fail "a newer version not offered again"
# A home with AgrOS's own repo (its settings made there, dotfiles-sync's): a file of yours that is a version committed
# there (copied in ahead of the package) left as it is and not said; one that isn't, offered as before
d=$t/home/Projects/agros
mkdir -p "$d/packages/agros-hyprland-settings" "$d/.config/caelestia" && : >"$d/packages/agros-hyprland-settings/PKGBUILD"
echo ahead >"$d/.config/caelestia/mine.lua"
git -C "$d" init -q && git -C "$d" add -A && git -C "$d" -c user.name=t -c user.email=t@t commit -qm ahead
echo ahead >"$h/caelestia/mine.lua"; rm -f "$h/caelestia/mine.lua.agros-new"
echo from-the-package >"$s/caelestia/mine.lua"; was=$(grep -c . "$t/warned"); run
[[ $(cat "$h/caelestia/mine.lua") == ahead && ! -e $h/caelestia/mine.lua.agros-new && $(grep -c . "$t/warned") == "$was" ]] ||
    fail "a file that is AgrOS's own repo's version offered or said as one you changed"
# ...or its copy there now, not committed yet (a change applied live ahead of its commit)
echo not-committed >"$d/.config/caelestia/mine.lua"; echo not-committed >"$h/caelestia/mine.lua"; run
[[ $(cat "$h/caelestia/mine.lua") == not-committed && ! -e $h/caelestia/mine.lua.agros-new && $(grep -c . "$t/warned") == "$was" ]] ||
    fail "a file that is AgrOS's own repo's copy, not committed yet, offered or said as one you changed"
echo mine-really >"$h/caelestia/mine.lua"; run
[[ $(cat "$h/caelestia/mine.lua.agros-new") == from-the-package && $(grep -c . "$t/warned") == $((was + 1)) ]] ||
    fail "an edit of yours not in AgrOS's repo no longer offered"
rm -rf "$d"
# Yours merged by hand (AgrOS's new version copied over it): the .agros-new beside it gone, nothing left to offer
cp "$h/caelestia/mine.lua.agros-new" "$h/caelestia/mine.lua"; run
[[ ! -e $h/caelestia/mine.lua.agros-new ]] || fail "an .agros-new left beside a setting that is AgrOS's current one"
# The bar's status icons (the sound one): an install from before AgrOS listed them gets /etc/skel's list in its own
# shell.json, once, its other settings kept; a list of its own left alone; no shell.json left with none (json-edit, beside
# it, starts a missing one as {})
cp "$here/.local/bin/json-edit" "$t/lib/bin/"
echo '{"bar": {"statusIcons": [{"enabled": true, "id": "audio"}], "x": 1}}' >"$s/caelestia/shell.json"
mark=$t/home/.local/state/agros/bar-status-icons
echo '{"bar": {"statusIcons": []}}' >"$h/caelestia/shell.json"; run
[[ $(jq -c .bar.statusIcons "$h/caelestia/shell.json") == '[]' ]] || fail "a list of the user's own replaced: $(cat "$h/caelestia/shell.json")"
rm -f "$mark"; echo '{"bar": {"y": 2}, "z": 3}' >"$h/caelestia/shell.json"; run
[[ $(jq -c '[.bar.statusIcons, .bar.y, .z]' "$h/caelestia/shell.json") == '[[{"enabled":true,"id":"audio"}],2,3]' ]] ||
    fail "AgrOS's status icons not added to a shell.json without them, or its settings lost: $(cat "$h/caelestia/shell.json")"
# ...once: taken out by the user, it stays out
echo '{"bar": {"y": 2}}' >"$h/caelestia/shell.json"; run
[[ $(jq -c . "$h/caelestia/shell.json") == '{"bar":{"y":2}}' ]] || fail "the status icons added again after the user took them out"
rm -f "$mark" "$h/caelestia/shell.json"; run
[[ ! -e $h/caelestia/shell.json ]] || fail "a missing shell.json made, for the status icons: $(cat "$h/caelestia/shell.json")"
# The lock screen's notifications hidden (lock.hideNotifs): a shell.json from before gets it once, its other settings
# kept; one of the user's own kept; turned off later, it stays off
mark=$t/home/.local/state/agros/lock-hide-notifs
rm -f "$mark"; echo '{"lock": {"useWallpaper": true}, "z": 3}' >"$h/caelestia/shell.json"; run
[[ $(jq -c '[.lock.hideNotifs, .lock.useWallpaper, .z]' "$h/caelestia/shell.json") == '[true,true,3]' ]] ||
    fail "lock.hideNotifs not added to a shell.json without it, or its settings lost: $(cat "$h/caelestia/shell.json")"
echo '{"lock": {}}' >"$h/caelestia/shell.json"; run
[[ $(jq -c . "$h/caelestia/shell.json") == '{"lock":{}}' ]] || fail "lock.hideNotifs added again after the user took it out"
rm -f "$mark"; echo '{"lock": {"hideNotifs": false}}' >"$h/caelestia/shell.json"; run
[[ $(jq -c .lock.hideNotifs "$h/caelestia/shell.json") == false ]] || fail "the user's own lock.hideNotifs replaced"
rm -f "$mark" "$h/caelestia/shell.json"; run
[[ ! -e $h/caelestia/shell.json ]] || fail "a missing shell.json made, for lock.hideNotifs: $(cat "$h/caelestia/shell.json")"
# AgrOS's Caelestia defaults from 2026-11 (the three fonts, the dashboard clock's seconds, forgiving search): each added
# once where there's none, the user's own kept; once only; no shell.json made for them
mark=$t/home/.local/state/agros/caelestia-defaults-2026-11
rm -f "$mark"; echo '{"appearance": {"font": {"mono": {"family": "Mine"}}}, "z": 3}' >"$h/caelestia/shell.json"; run
[[ $(jq -c '[.appearance.font.body.family, .appearance.font.title.family, .appearance.font.mono.family, .dashboard.showClockSeconds, .launcher.useFuzzy.apps, .z]' "$h/caelestia/shell.json") == '["JetBrainsMono Nerd Font","JetBrainsMono Nerd Font","Mine",true,true,3]' ]] ||
    fail "Caelestia's new defaults not added, or the user's own replaced: $(cat "$h/caelestia/shell.json")"
echo '{"dashboard": {"showClockSeconds": false}}' >"$h/caelestia/shell.json"; run
[[ $(jq -c . "$h/caelestia/shell.json") == '{"dashboard":{"showClockSeconds":false}}' ]] || fail "Caelestia's new defaults added again"
rm -f "$mark" "$h/caelestia/shell.json"; run
[[ ! -e $h/caelestia/shell.json ]] || fail "a missing shell.json made, for Caelestia's defaults: $(cat "$h/caelestia/shell.json")"
# Fewer apps in the launcher (2026-12): added once to the user's list, theirs kept and none twice; one shown again
# later stays shown; no shell.json made for them
mark=$t/home/.local/state/agros/launcher-hidden-2026-12
rm -f "$mark"; echo '{"launcher": {"hiddenApps": ["^vim$", "mpv"]}, "z": 3}' >"$h/caelestia/shell.json"; run
[[ $(jq -c '[.launcher.hiddenApps[0:4], (.launcher.hiddenApps | length), (.launcher.hiddenApps | unique | length), .z]' "$h/caelestia/shell.json") == '[["^vim$","mpv","gammastep-indicator","cups"],13,13,3]' ]] ||
    fail "the launcher's new hidden apps not added once, or the user's list lost: $(cat "$h/caelestia/shell.json")"
echo '{"launcher": {"hiddenApps": []}}' >"$h/caelestia/shell.json"; run
[[ $(jq -c . "$h/caelestia/shell.json") == '{"launcher":{"hiddenApps":[]}}' ]] || fail "the launcher's hidden apps added again"
rm -f "$mark" "$h/caelestia/shell.json"; run
[[ ! -e $h/caelestia/shell.json ]] || fail "a missing shell.json made, for the hidden apps: $(cat "$h/caelestia/shell.json")"
# ...and those that are Flatpaks now (mpv's, Protontricks'), the same way: once, the user's list kept
touch "$mark"  # (the list before, 2026-12's, done: this one alone)
mark=$t/home/.local/state/agros/launcher-hidden-flatpaks
rm -f "$mark"; echo '{"launcher": {"hiddenApps": ["mine", "io.mpv.Mpv"]}}' >"$h/caelestia/shell.json"; run
[[ $(jq -c .launcher.hiddenApps "$h/caelestia/shell.json") == '["mine","io.mpv.Mpv","com.github.Matoking.protontricks"]' ]] ||
    fail "the tools' Flatpaks not hidden once, or the user's list lost: $(jq -c .launcher "$h/caelestia/shell.json")"
echo '{"launcher": {"hiddenApps": []}}' >"$h/caelestia/shell.json"; run
[[ $(jq -c .launcher.hiddenApps "$h/caelestia/shell.json") == '[]' ]] || fail "the tools' Flatpaks hidden again"
rm -f "$h/caelestia/shell.json"
# Faugus's auto-create-shortcuts: on once, the rest of its config kept; turned off later it stays off; none yet: made
# with just that; one jq can't read left as it is
fc=$h/faugus-launcher/config.json mark=$t/home/.local/state/agros/faugus-auto-shortcuts
rm -f "$mark" "$fc"; run
[[ $(jq -c . "$fc") == '{"auto-create-shortcuts":"True","default-runner":"Proton-GE Latest"}' ]] ||
    fail "no Faugus config made with auto-create-shortcuts and the latest GE-Proton: $(cat "$fc")"
rm -f "$mark"; echo '{"auto-create-shortcuts": "False", "default-runner": "GE"}' >"$fc"; run
[[ $(jq -c . "$fc") == '{"auto-create-shortcuts":"True","default-runner":"GE"}' ]] || fail "Faugus's auto-create-shortcuts not turned on, or its config lost: $(cat "$fc")"
echo '{"auto-create-shortcuts": "False"}' >"$fc"; run
[[ $(jq -r '."auto-create-shortcuts"' "$fc") == False ]] || fail "Faugus's auto-create-shortcuts turned on again"
# Faugus's default Proton: CachyOS's (its own default) the latest GE-Proton, at every login; one you picked (GE, above) kept
echo '{"default-runner": "Proton-CachyOS Latest", "x": 1}' >"$fc"; run
[[ $(jq -c . "$fc") == '{"default-runner":"Proton-GE Latest","x":1}' ]] || fail "Faugus's default not moved off CachyOS's Proton: $(cat "$fc")"
rm -f "$mark"; echo 'not json' >"$fc"; run
[[ $(cat "$fc") == 'not json' && ! -e $mark ]] || fail "a Faugus config jq can't read changed or marked done"
# Faugus's Flatpak installed: its own config (~/.var/app/<id>/config) changed, the package's left alone
ffc=$t/home/.var/app/io.github.Faugus.faugus-launcher/config/faugus-launcher/config.json
echo io.github.Faugus.faugus-launcher >"$t/flatpaks"; mkdir -p "${ffc%/*}"
echo '{"default-runner": "Proton-CachyOS Latest"}' >"$ffc"; echo '{"default-runner": "Proton-CachyOS Latest"}' >"$fc"; run
[[ $(jq -r '."default-runner"' "$ffc") == "Proton-GE Latest" && $(jq -r '."default-runner"' "$fc") == "Proton-CachyOS Latest" ]] ||
    fail "Faugus's Flatpak's config not the one set: $(cat "$ffc") / $(cat "$fc")"
rm -f "$t/flatpaks"
# AgrOS's default apps for the types yours names none for: each added once (one you remove later stays removed), only
# with its app installed, yours kept; your other sections kept
mkdir -p "$t/home/.local/share/applications"
printf '[Desktop Entry]\nType=Application\nName=P\nExec=/usr/bin/true\n' >"$t/home/.local/share/applications/photos.desktop"
printf '%s\n' '[Default Applications]' 'image/png=photos.desktop;' 'text/plain=editor.desktop;' 'video/mp4=photos.desktop;' >"$s/mimeapps.list"
printf '%s\n' '[Added Associations]' 'a/b=x.desktop;' '' '[Default Applications]' 'video/mp4=mine.desktop;' >"$h/mimeapps.list"
rm -f "$t/home/.local/state/agros/default-apps-offered"; run
[[ $(cat "$h/mimeapps.list") == $'[Added Associations]\na/b=x.desktop;\n\n[Default Applications]\nimage/png=photos.desktop;\nvideo/mp4=mine.desktop;' ]] ||
    fail "AgrOS's default apps not added where yours names none (yours kept, one not installed left out): $(cat "$h/mimeapps.list")"
printf '%s\n' '[Default Applications]' >"$h/mimeapps.list"; run
[[ $(cat "$h/mimeapps.list") == '[Default Applications]' ]] || fail "a default app you removed added again: $(cat "$h/mimeapps.list")"
# (its app installed later: offered then)
printf '[Desktop Entry]\nType=Application\nName=E\nExec=/usr/bin/true\n' >"$t/home/.local/share/applications/editor.desktop"; run
grep -qx 'text/plain=editor.desktop;' "$h/mimeapps.list" || fail "a default app installed later not offered: $(cat "$h/mimeapps.list")"
# (GNOME's Text Editor, AgrOS's default before its own: AgrOS's in its place once that's installed, once only)
printf '%s\n' '[Default Applications]' 'text/plain=org.gnome.TextEditor.desktop;' 'text/x-c=org.gnome.TextEditor.desktop;' >"$h/mimeapps.list"; run
grep -qx 'text/plain=org.gnome.TextEditor.desktop;' "$h/mimeapps.list" || fail "GNOME's Text Editor replaced before AgrOS's is installed"
printf '[Desktop Entry]\nType=Application\nName=T\nExec=/usr/bin/true\n' >"$t/home/.local/share/applications/org.agros.TextEditor.desktop"; run
[[ $(cat "$h/mimeapps.list") == $'[Default Applications]\ntext/plain=org.agros.TextEditor.desktop;\ntext/x-c=org.agros.TextEditor.desktop;' ]] ||
    fail "GNOME's Text Editor not replaced by AgrOS's: $(cat "$h/mimeapps.list")"
sed -i 's/org.agros/org.gnome/' "$h/mimeapps.list"; run
grep -qx 'text/plain=org.gnome.TextEditor.desktop;' "$h/mimeapps.list" || fail "GNOME's Text Editor, picked again, replaced again"
# (Thunar, folders' default and the dock's pin before File Explorer: File Explorer in their places once it's installed,
# once only)
pins=$h/quickshell/sidedock/pins.json
mkdir -p "${pins%/*}" && echo '["thunar","foot"]' >"$pins"
printf '%s\n' '[Default Applications]' 'inode/directory=thunar.desktop;' >"$h/mimeapps.list"; run
[[ $(jq -c . "$pins") == '["thunar","foot"]' ]] && grep -qx 'inode/directory=thunar.desktop;' "$h/mimeapps.list" ||
    fail "Thunar replaced before File Explorer is installed"
printf '[Desktop Entry]\nType=Application\nName=F\nExec=/usr/bin/true\n' >"$t/home/.local/share/applications/org.agros.Files.desktop"; run
[[ $(jq -c . "$pins") == '["org.agros.Files","foot"]' ]] && grep -qx 'inode/directory=org.agros.Files.desktop;' "$h/mimeapps.list" ||
    fail "Thunar not replaced by File Explorer: $(cat "$pins" "$h/mimeapps.list")"
echo '["thunar"]' >"$pins" && sed -i 's/org.agros.Files/thunar/' "$h/mimeapps.list"; run
[[ $(jq -c . "$pins") == '["thunar"]' ]] && grep -qx 'inode/directory=thunar.desktop;' "$h/mimeapps.list" ||
    fail "Thunar, picked again, replaced again"
# (VLC's and gThumb's Flatpaks, videos', music's and pictures' defaults and pins before Media Player and Photos: the
# same, each once its app is installed)
echo '["org.videolan.VLC","org.gnome.gThumb"]' >"$pins"
printf '%s\n' '[Default Applications]' 'video/mp4=org.videolan.VLC.desktop;' 'audio/mpeg=vlc.desktop;' \
    'image/png=org.gnome.gThumb.desktop;swappy.desktop;' >"$h/mimeapps.list"
printf '[Desktop Entry]\nType=Application\nName=M\nExec=/usr/bin/true\n' >"$t/home/.local/share/applications/org.agros.MediaPlayer.desktop"; run
[[ $(jq -c . "$pins") == '["org.agros.MediaPlayer","org.gnome.gThumb"]' ]] && grep -qx 'video/mp4=org.agros.MediaPlayer.desktop;' "$h/mimeapps.list" &&
    grep -qx 'audio/mpeg=org.agros.MediaPlayer.desktop;' "$h/mimeapps.list" && grep -qx 'image/png=org.gnome.gThumb.desktop;swappy.desktop;' "$h/mimeapps.list" ||
    fail "VLC not replaced by Media Player, or gThumb replaced before Photos is installed: $(cat "$pins" "$h/mimeapps.list")"
printf '[Desktop Entry]\nType=Application\nName=P\nExec=/usr/bin/true\n' >"$t/home/.local/share/applications/org.agros.Photos.desktop"; run
[[ $(jq -c . "$pins") == '["org.agros.MediaPlayer","org.agros.Photos"]' ]] && grep -qx 'image/png=org.agros.Photos.desktop;swappy.desktop;' "$h/mimeapps.list" ||
    fail "gThumb not replaced by Photos: $(cat "$pins" "$h/mimeapps.list")"
sed -i 's/org.agros.MediaPlayer/org.videolan.VLC/' "$h/mimeapps.list"; run
grep -qx 'video/mp4=org.videolan.VLC.desktop;' "$h/mimeapps.list" || fail "VLC, picked again, replaced again"
rm -f "$s/mimeapps.list" "$h/mimeapps.list" "$pins"
# VSCodium's settings.json from before window.restoreWindows: gets it once, its other settings kept; a value of the
# user's own kept; one with comments (jq can't read it) left byte for byte; none made where there's none
code=$h/VSCodium/User/settings.json mark=$t/home/.local/state/agros/vscodium-restore-windows
mkdir -p "${code%/*}"; run
[[ ! -e $code && ! -e $mark ]] || fail "a missing VSCodium settings.json made"
printf '{\n    // mine\n    "a": 1\n}\n' >"$code"; cp "$code" "$t/commented"; run
cmp -s "$code" "$t/commented" && [[ ! -e $mark ]] || fail "a VSCodium settings.json with comments changed or marked done"
echo '{"window.restoreWindows": "all"}' >"$code"; run
[[ $(jq -r '."window.restoreWindows"' "$code") == all ]] || fail "the user's own window.restoreWindows replaced"
rm -f "$mark"; echo '{"a": 1}' >"$code"; run
[[ $(jq -c '."window.restoreWindows"' "$code") == '"folders"' && $(jq -c .a "$code") == 1 ]] ||
    fail "window.restoreWindows not added to VSCodium's settings, or its settings lost: $(cat "$code")"
# ...once: taken out by the user, it stays out
echo '{"a": 1}' >"$code"; run
[[ $(jq -c . "$code") == '{"a":1}' ]] || fail "window.restoreWindows added again after the user took it out"
# window.dialogStyle the same way (GTK's dialogs as wide as a long link): added once, the user's own value kept
code_mark=$t/home/.local/state/agros/vscodium-dialog-style
[[ -e $code_mark ]] || fail "window.dialogStyle not marked done"
rm -f "$code_mark"; echo '{"a": 1}' >"$code"; run
[[ $(jq -c . "$code") == '{"a":1,"window.dialogStyle":"custom"}' ]] ||
    fail "window.dialogStyle not added to VSCodium's settings, or its settings lost: $(cat "$code")"
rm -f "$code_mark"; echo '{"window.dialogStyle": "native"}' >"$code"; run
[[ $(jq -r '."window.dialogStyle"' "$code") == native ]] || fail "the user's own window.dialogStyle replaced"
echo '{"a": 1}' >"$code"; run
[[ $(jq -c . "$code") == '{"a":1}' ]] || fail "window.dialogStyle added again after the user took it out"
# Claude Code's sessions folder (the Usage extension's error without it): made once, and one deleted stays deleted
[[ -d $t/home/.claude/projects ]] || fail "Claude Code's projects folder not made"
rm -r "$t/home/.claude"; run
[[ ! -e $t/home/.claude ]] || fail "Claude Code's folder, deleted, made again"
# Run for each user right after an update of AgrOS's settings or programs, not only at the next login (swappy's new
# config waited for one): a pacman hook agros-system installs, on both packages' install and upgrade, after the
# transaction, through agros-each-user, and before AgrOS's other hooks for each user (pacman runs them by file name:
# the config hypr-config-check checks is the updated one)
sys=$here/packages/agros-system
hooks=$(cd "$sys" && eval "printf '%s\n' $(sed -n 's|.*install -Dm644 -t "$pkgdir/usr/share/libalpm/hooks" ||p' PKGBUILD)" | LC_ALL=C sort)
links=$(cd "$sys" && grep -lx 'Exec = /usr/lib/agros/bin/agros-each-user\( --limit [0-9]*\)\? agros-links' $hooks) || true
[[ -n $links ]] || fail "no pacman hook agros-system installs runs agros-links for each user: $hooks"
for l in 'Operation = Install' 'Operation = Upgrade' 'Target = agros-hyprland-settings' 'Target = agros-scripts' \
    'When = PostTransaction'; do
    grep -qxF "$l" "$sys/$links" || fail "$links: no \"$l\""
done
for k in $hooks; do
    [[ $k == "$links" ]] && break
    ! grep -q 'agros-each-user' "$sys/$k" || fail "$k, run for each user, comes before $links"
done
# NVIDIA's shaders: Steam's games' from Lutris's folder moved into the driver's own (one already there kept), and a
# replaced driver's folders gone once its version changed, not on a same-version reinstall
c=$t/home/.cache g=37427d949c5fe9ac
mkdir -p "$c/lutris/shaders/steam/GLCache/new/$g" "$c/nvidia/GLCache/new/$g" "$c/nvidia/GLCache/old/$g" \
    "$c/lutris/shaders/wine/GLCache/old/$g" "$t/pacman/nvidia-utils-620.73.04-1"
for f in a.toc a.bin b.toc b.bin; do echo lutris >"$c/lutris/shaders/steam/GLCache/new/$g/$f"; done
echo mine >"$c/nvidia/GLCache/new/$g/b.toc"
echo old >"$c/nvidia/GLCache/old/$g/x.bin"; echo old >"$c/lutris/shaders/wine/GLCache/old/$g/y.bin"
touch -d '-2 days' "$c/nvidia/GLCache/old/$g/x.bin" "$c/lutris/shaders/wine/GLCache/old/$g/y.bin"
printf '%%NAME%%\nnvidia-utils\n\n%%VERSION%%\n620.73.04-1\n\n%%INSTALLDATE%%\n%s\n' "$(date -d '-1 day' +%s)" \
    >"$t/pacman/nvidia-utils-620.73.04-1/desc"
run >/dev/null
[[ $(cat "$c/nvidia/GLCache/new/$g/a.toc" "$c/nvidia/GLCache/new/$g/a.bin" 2>&1) == $'lutris\nlutris' ]] ||
    fail "Steam's shaders in Lutris's folder not moved into NVIDIA's"
[[ $(cat "$c/nvidia/GLCache/new/$g/b.toc") == mine && ! -e $c/nvidia/GLCache/new/$g/b.bin ]] ||
    fail "a game's shaders already in NVIDIA's folder replaced by Lutris's"
[[ ! -e $c/lutris/shaders/steam/GLCache ]] || fail "Lutris's Steam shader folder left behind"
[[ ! -e $c/nvidia/GLCache/old && ! -e $c/lutris/shaders/wine/GLCache/old ]] || fail "a replaced driver's shaders kept"
[[ -e $c/nvidia/GLCache/new ]] || fail "the installed driver's shaders deleted"
[[ $(cat "$t/home/.local/state/agros/nvidia-shaders-driver") == 620.73.04 ]] || fail "the driver's version not noted"
mkdir -p "$c/nvidia/GLCache/unused/$g"; echo x >"$c/nvidia/GLCache/unused/$g/z.bin"
touch -d '-2 days' "$c/nvidia/GLCache/unused/$g/z.bin"
sed -i 's/^620.73.04-1$/620.73.04-2/' "$t/pacman/nvidia-utils-620.73.04-1/desc"
run >/dev/null
[[ -e $c/nvidia/GLCache/unused ]] || fail "shaders deleted on a same-version reinstall of the driver"
# Capri's Super menu entry as AgrOS's capri-update wrote it: gone once ~/.local/bin/capri (AgrOS's link) is, as it
# then started nothing; one of her own app's (another Exec), or with a capri of yours there, kept
a=$t/home/.local/share/applications
printf '#!/bin/sh\n' >"$t/lib/bin/capri"; chmod +x "$t/lib/bin/capri"
run >/dev/null
printf '[Desktop Entry]\nName=Capri\nExec="%s"\n' "$t/home/.local/bin/capri" >"$a/capri.desktop"
printf '[Desktop Entry]\nName=Capri\nExec=capri\nNoDisplay=true\n' >"$a/capri-desktop-windows.desktop"
run >/dev/null
[[ -e $a/capri.desktop ]] || fail "Capri's menu entry removed while AgrOS's capri was still there"
rm "$t/lib/bin/capri"; run >/dev/null
[[ ! -e $t/home/.local/bin/capri && ! -L $t/home/.local/bin/capri ]] || fail "AgrOS's capri link, its program gone, kept"
[[ ! -e $a/capri.desktop ]] || fail "Capri's menu entry from capri-update left, starting nothing"
[[ -e $a/capri-desktop-windows.desktop ]] || fail "her own app's entry removed"
printf '[Desktop Entry]\nName=Capri\nExec="%s"\n' "$t/home/.local/bin/capri" >"$a/capri.desktop"
printf '#!/bin/sh\n' >"$t/home/.local/bin/capri"; run >/dev/null
[[ -e $a/capri.desktop ]] || fail "Capri's menu entry removed with a capri of the user's own there"
# All the rest of Capri as AgrOS installed her, once, where that install is: her clone and builds, her menu and Startup
# entries starting AgrOS's capri, her log and state; her data too, unless her own app is installed (a package here)
oldcapri() {
    mkdir -p "$t/home/.local/share/capri/src" "$t/home/.local/share/capri-data/capri_chat" "$t/home/.config/capri" \
        "$t/home/.cache/capri" "$t/home/.config/autostart" "$t/home/.local/state"
    ln -sfn 7cda5b2 "$t/home/.local/share/capri/current"
    printf '%s\n' '[Desktop Entry]' "Exec=\"$t/home/.local/bin/capri\" --hidden" >"$t/home/.config/autostart/capri.desktop"
    printf '%s\n' '[Desktop Entry]' 'Name=Capri' "Exec=\"$t/home/.local/bin/capri\"" >"$a/capri.desktop"
    echo log >"$t/home/.cache/capri.log"; : >"$t/home/.local/state/capri-update.lock"
}
rm -f "$t/home/.local/bin/capri"
oldcapri
# (her build running, as at login: ended first, not left on screen writing her data back)
mkdir -p "$t/home/.local/share/capri/7cda5b2" && cp "$(command -v sleep)" "$t/home/.local/share/capri/7cda5b2/capri"
( "$t/home/.local/share/capri/current/capri" 60 & )
pgrep -f "^$t/home/.local/share/capri/" >/dev/null || fail "the test's running Capri didn't start"
out=$(run)
! pgrep -f "^$t/home/.local/share/capri/" >/dev/null || { pkill -KILL -f "^$t/home/.local/share/capri/"; fail "Capri left running from her build taken away"; }
[[ ! -e $t/home/.local/share/capri && ! -e $t/home/.config/autostart/capri.desktop && ! -e $a/capri.desktop &&
    ! -e $t/home/.cache/capri.log && ! -e $t/home/.local/state/capri-update.lock ]] ||
    fail "Capri as AgrOS installed her not all taken away: $(ls -a "$t/home/.local/share" "$t/home/.config/autostart" "$a")"
[[ ! -e $t/home/.local/share/capri-data && ! -e $t/home/.config/capri && ! -e $t/home/.cache/capri &&
    ! -e $a/capri-desktop-windows.desktop ]] || fail "Capri's data kept with no app of hers installed"
[[ $out == *"Capri as AgrOS installed her taken away"* ]] || fail "Capri's removal not said: $out"
# (a Capri checkout of the user's own at capri/src, with no old install's link: left alone)
mkdir -p "$t/home/.local/share/capri/src/.git"; run >/dev/null
[[ -d $t/home/.local/share/capri/src/.git ]] || fail "a Capri checkout of the user's own taken away"
# (but the old install's clone whose first build never finished, its build.log beside it, no link yet: taken away)
echo failed >"$t/home/.local/share/capri/build.log"; run >/dev/null
[[ ! -e $t/home/.local/share/capri ]] || fail "an old Capri install that never finished its first build left behind"
rm -rf "$t/home/.local/share/capri"
oldcapri
PKGS=capri-desktop run >/dev/null
[[ ! -e $t/home/.local/share/capri && -d $t/home/.local/share/capri-data && -d $t/home/.config/capri && -d $t/home/.cache/capri ]] ||
    fail "Capri's data taken with her own app installed, or her old build kept"

# Files' side bar: the home's own Downloads, Pictures... pinned (those there are), once: deleted, they stay deleted
mkdir -p "$t/home/Downloads" "$t/home/My Pictures"
# shellcheck disable=SC2016  # ($HOME as user-dirs.dirs has it)
printf 'XDG_DOWNLOAD_DIR="$HOME/Downloads"\nXDG_PICTURES_DIR="$HOME/My Pictures"\nXDG_MUSIC_DIR="$HOME/Gone"\n' \
    >"$t/home/.config/user-dirs.dirs"
run >/dev/null
[[ $(cat "$t/home/.config/gtk-3.0/bookmarks") == "file://$t/home/Downloads"$'\n'"file://$t/home/My%20Pictures" ]] ||
    fail "the home's folders not pinned in Files' side bar: $(cat "$t/home/.config/gtk-3.0/bookmarks")"
rm "$t/home/.config/gtk-3.0/bookmarks"
run >/dev/null
[[ ! -e $t/home/.config/gtk-3.0/bookmarks ]] || fail "Files' pinned folders back after you deleted them"
# Caelestia 2.0.0's config.json (was cli.json): an edited cli.json carried over as config.json, its edits kept, AgrOS's
# record and post-hook added only where there's none; a config.json already there left alone, cli.json read by nothing
mkdir -p "$h/caelestia"; rm -f "$t/home/.local/state/agros/caelestia-cli-json" "$h/caelestia/config.json"
printf '{"theme": {"postHook": "~/mine"}, "mine": 1}' >"$h/caelestia/cli.json"; run >/dev/null
[[ $(jq -c . "$h/caelestia/config.json") == '{"theme":{"postHook":"~/mine"},"mine":1,"record":{"extraArgs":["-fallback-cpu-encoding","yes"]}}' ]] ||
    fail "an edited cli.json not carried over as config.json: $(cat "$h/caelestia/config.json")"
echo '{"theme": {"postHook": "~/theirs"}}' >"$h/caelestia/config.json"; run >/dev/null
# shellcheck disable=SC2088  # (the text as the file has it, not a path)
[[ $(jq -r .theme.postHook "$h/caelestia/config.json") == '~/theirs' ]] || fail "a config.json already there changed"
rm -f "$t/home/.local/state/agros/caelestia-cli-json" "$h/caelestia/config.json"; echo 'not json' >"$h/caelestia/cli.json"; run >/dev/null
[[ ! -e $h/caelestia/config.json && ! -e $t/home/.local/state/agros/caelestia-cli-json ]] ||
    fail "a cli.json jq can't read carried over or marked done"
rm -f "$h/caelestia/cli.json"
# (an unedited cli.json: the same as skel's config.json by jq -S, however written. Not carried over (json-edit would
# rewrite it and the skel-versions check would call it edited): the copy below puts AgrOS's file in byte for byte,
# with no .agros-new beside it)
cp "$here/.config/caelestia/config.json" "$s/caelestia/config.json"
printf '{"theme": {"postHook": "~/.local/bin/amoled-apps"}, "record": {"extraArgs": ["-fallback-cpu-encoding", "yes"]}}' \
    >"$h/caelestia/cli.json"
run >/dev/null
cmp -s "$h/caelestia/config.json" "$s/caelestia/config.json" || fail "an unedited cli.json not replaced by AgrOS's config.json byte for byte: $(cat "$h/caelestia/config.json")"
[[ ! -e $h/caelestia/config.json.agros-new ]] || fail "an unedited cli.json left a config.json.agros-new beside it"
rm -f "$h/caelestia/cli.json"
# The keys' apps in config.json (Caelestia 2.7, no longer hypr-vars.lua's): a config.json of the user's without them
# gets AgrOS's, once, each only where it has none, its other settings kept; AgrOS's own left byte for byte
mark=$t/home/.local/state/agros/caelestia-apps-2027-01
rm -f "$mark"; echo '{"scheme": {"smart": {"mode": false}}, "apps": {"browser": ["mine"]}}' >"$h/caelestia/config.json"; run >/dev/null
[[ $(jq -c '[.scheme.smart.mode, .apps.browser, .apps.fileExplorer, .apps.audioSettings[1]]' "$h/caelestia/config.json") == \
    '[false,["mine"],["agros-files"],"com.saivert.pwvucontrol"]' && -e $mark ]] ||
    fail "the keys' apps not added to a config.json without them, or its own changed: $(cat "$h/caelestia/config.json")"
echo '{"x": 1}' >"$h/caelestia/config.json"; run >/dev/null
[[ $(jq -c . "$h/caelestia/config.json") == '{"x":1}' ]] || fail "the keys' apps added again once done"
rm -f "$mark"; cp "$s/caelestia/config.json" "$h/caelestia/config.json"; run >/dev/null
cmp -s "$h/caelestia/config.json" "$s/caelestia/config.json" && [[ -e $mark ]] ||
    fail "AgrOS's own config.json rewritten for the keys' apps: $(cat "$h/caelestia/config.json")"
grep -qE '^\s*(terminal|browser|editor|fileExplorer|audioSettings)\s*=' "$here/.config/caelestia/hypr-vars.lua" &&
    fail "hypr-vars.lua sets an app Caelestia 2.7 reads from config.json (a notice at every start of Hyprland)"
rm -f "$s/caelestia/config.json"
echo "ok agros-links"
