#!/usr/bin/env bash
# game-hdr: a game started in HDR (Proton's Wayland driver with HDR) only when the focused screen takes HDR (its EDID);
# a game's own setting, Settings' games.hdr off and Steam itself left alone. --install: in every installed game's Steam
# launch options (not Proton's or the redistributables' entries), the old nvidia-shader-fix's taken out (it no longer
# exists: the game wouldn't start), the file not written again by a second run; Lutris's command prefix only where there
# are no Lutris system settings yet
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
home=$t/home
mkdir -p "$home/.config/dots" "$t/bin" "$t/sys/class/drm/card0-DP-1" "$t/sys/class/drm/card0-DP-2"
# (DP-2's EDID: a CTA-861 block whose HDR static metadata lists PQ; DP-1's only SDR)
python3 -I - "$t" <<'P'
import sys
t = sys.argv[1]
def edid(eotf):
    return bytes(128) + bytes([0x02, 0x03, 8, 0, 0xE3, 0x06, eotf, 0x01]) + bytes(120)
open(f"{t}/sys/class/drm/card0-DP-1/edid", "wb").write(edid(0x01))
open(f"{t}/sys/class/drm/card0-DP-2/edid", "wb").write(edid(0x05))
P
# (hyprctl: the focused screen is $FOCUS)
printf '#!/bin/sh\necho "[{\\"name\\":\\"DP-1\\",\\"focused\\":$([ "$FOCUS" = DP-1 ] && echo true || echo false)},{\\"name\\":\\"DP-2\\",\\"focused\\":$([ "$FOCUS" = DP-2 ] && echo true || echo false)}]"\n' >"$t/bin/hyprctl"
# (steam-start: Lutris's Steam runner, its environment printed)
printf '#!/bin/sh\nenv\n' >"$t/bin/steam-start"
chmod +x "$t/bin/"*
mkdir -p "$t/run"
export XDG_RUNTIME_DIR=$t/run  # (the screen last clicked on: none, unless a check below writes one)
hdr() {  # hdr <focused screen> [env...]: the game's PROTON_ENABLE_HDR, or "-"
    local f=$1; shift
    env -u PROTON_ENABLE_HDR -u PROTON_ENABLE_WAYLAND "$@" HOME="$home" FOCUS="$f" SYSFS="$t/sys" PATH="$t/bin:$PATH" \
        python3 "$here/.local/bin/game-hdr" sh -c 'echo "${PROTON_ENABLE_HDR:--}${PROTON_ENABLE_WAYLAND:+ wayland}"'
}
[[ $(hdr DP-2) == "1 wayland" ]] || fail "a game on an HDR screen not started in HDR: $(hdr DP-2)"
[[ $(hdr DP-1) == "-" ]] || fail "a game on an SDR screen started in HDR: $(hdr DP-1)"
# Steam's overlay: out of a game on the Wayland driver (there each key and pointer event came to hold a frame 50 ms),
# whatever else is preloaded kept; a game on XWayland keeps it
preload() {  # preload <focused screen> [more of LD_PRELOAD]: the game's LD_PRELOAD, or "-"
    env -u PROTON_ENABLE_HDR -u PROTON_ENABLE_WAYLAND HOME="$home" FOCUS="$1" SYSFS="$t/sys" PATH="$t/bin:$PATH" \
        LD_PRELOAD="/s/steamrt64/gameoverlayrenderer.so:/s/steamrt32/gameoverlayrenderer.so${2:-}" \
        python3 "$here/.local/bin/game-hdr" sh -c 'echo "${LD_PRELOAD:--}"' 2>/dev/null
}
[[ $(preload DP-2) == "-" ]] || fail "a game on the Wayland driver started with Steam's overlay: $(preload DP-2)"
[[ $(preload DP-2 :/usr/lib/mine.so) == "/usr/lib/mine.so" ]] || fail "another preload lost: $(preload DP-2 :/usr/lib/mine.so)"
[[ $(preload DP-1) == *32/gameoverlayrenderer.so ]] || fail "a game on XWayland lost Steam's overlay: $(preload DP-1)"
# The screen it was started from (last clicked on, in the 2 minutes before: Hyprland's note), not the focused one: HDR
# decided for it, and the screen passed on to the game (AGROS_GAME_SCREEN: its window goes there)
screen() { env -u AGROS_GAME_SCREEN HOME="$home" FOCUS="$1" SYSFS="$t/sys" PATH="$t/bin:$PATH" python3 "$here/.local/bin/game-hdr" sh -c 'echo "${AGROS_GAME_SCREEN:--} ${PROTON_ENABLE_HDR:--}"'; }
[[ $(screen DP-1) == "DP-1 -" ]] || fail "no click noted: not the focused screen passed on: $(screen DP-1)"
echo "DP-2 $(date +%s)" >"$t/run/agros-last-input"
[[ $(screen DP-1) == "DP-2 1" ]] || fail "started from the HDR screen, the pointer since on the other: $(screen DP-1)"
echo "DP-2 $(($(date +%s) - 600))" >"$t/run/agros-last-input"
[[ $(screen DP-1) == "DP-1 -" ]] || fail "a click 10 minutes before taken for where it was started: $(screen DP-1)"
rm "$t/run/agros-last-input"
[[ $(hdr DP-2 PROTON_ENABLE_HDR=0) == "0" ]] || fail "a game kept in SDR by its launch options put in HDR: $(hdr DP-2 PROTON_ENABLE_HDR=0)"
echo '{"games.hdr": false}' >"$home/.config/dots/settings.json"
[[ $(hdr DP-2) == "-" ]] || fail "games.hdr off, a game still put in HDR"
# MangoHud in every game: only with games.mangohud on, never over a game's own MANGOHUD, never for Steam itself
mango() { env -u MANGOHUD "$@" HOME="$home" FOCUS=DP-1 SYSFS="$t/sys" PATH="$t/bin:$PATH" python3 "$here/.local/bin/game-hdr" sh -c 'echo "${MANGOHUD:--}"'; }
[[ $(mango) == "-" ]] || fail "MangoHud on in a game with games.mangohud unset"
echo '{"games.mangohud": true, "games.hdr": false}' >"$home/.config/dots/settings.json"
[[ $(mango) == "1" ]] || fail "games.mangohud on, a game started without MangoHud: $(mango)"
[[ $(mango MANGOHUD=0) == "0" ]] || fail "a game's own MANGOHUD=0 overridden"
grep -q '^MANGOHUD=' < <(env -u MANGOHUD HOME="$home" FOCUS=DP-1 SYSFS="$t/sys" PATH="$t/bin:$PATH" python3 "$here/.local/bin/game-hdr" steam-start) &&
    fail "Steam itself started with MangoHud: every game it starts would be"
rm "$home/.config/dots/settings.json"
out=$(env -u PROTON_ENABLE_HDR HOME="$home" FOCUS=DP-2 SYSFS="$t/sys" PATH="$t/bin:$PATH" python3 "$here/.local/bin/game-hdr" steam-start)
grep -q '^PROTON_ENABLE_HDR=' <<<"$out" && fail "Steam itself (Lutris's Steam runner) started in HDR: every game it starts would be"

# --install: every installed game's launch options, the old nvidia-shader-fix's taken out (another home's too), not the
# tools'
steam=$home/.local/share/Steam
mkdir -p "$steam/steamapps" "$steam/userdata/1/config" "$home/.local/share/lutris"
printf '"AppState"\n{\n\t"appid"\t\t"100"\n\t"name"\t\t"A Game"\n}\n' >"$steam/steamapps/appmanifest_100.acf"
printf '"AppState"\n{\n\t"appid"\t\t"228980"\n\t"name"\t\t"Steamworks Common Redistributables"\n}\n' >"$steam/steamapps/appmanifest_228980.acf"
# (and a second library whose path holds brackets, "Games [SSD]": a glob pattern if not escaped, matching nothing)
lib2="$t/Games [SSD]"
mkdir -p "$lib2/steamapps"
printf '"AppState"\n{\n\t"appid"\t\t"200"\n\t"name"\t\t"B Game"\n}\n' >"$lib2/steamapps/appmanifest_200.acf"
printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n\t"1"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' "$steam" "$lib2" >"$steam/steamapps/libraryfolders.vdf"
me=$home/.local/bin/game-hdr
printf '"UserLocalConfigStore"\n{\n\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n\t\t\t\t"apps"\n\t\t\t\t{\n\t\t\t\t\t"100"\n\t\t\t\t\t{\n\t\t\t\t\t\t"LaunchOptions"\t\t"%s %%command%% -x"\n\t\t\t\t\t}\n\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n}\n' "/home/other/.local/bin/nvidia-shader-fix" >"$steam/userdata/1/config/localconfig.vdf"
HOME=$home python3 "$here/.local/bin/game-hdr" --install
conf=$steam/userdata/1/config/localconfig.vdf
grep -qF "\"$me %command% -x\"" "$conf" || fail "not in the game's launch options, or the old nvidia-shader-fix's kept: $(grep LaunchOptions "$conf")"
grep -qF "$me %command%" <<<"$(grep -A3 '"200"' "$conf")" || fail "a game in a library whose path holds brackets left out: $(cat "$conf")"
grep -q '"228980"' "$conf" && fail "put in a redistributables' entry"
before=$(cat "$conf")
HOME=$home python3 "$here/.local/bin/game-hdr" --install
[[ $(cat "$conf") == "$before" ]] || fail "a second install changed the launch options again"
# Lutris: its command prefix where there were no system settings; yours kept
grep -qxF "  prefix_command: $me" "$home/.local/share/lutris/system.yml" || fail "Lutris's command prefix not set"
echo 'system: {}' >"$home/.local/share/lutris/system.yml"
HOME=$home python3 "$here/.local/bin/game-hdr" --install
[[ $(cat "$home/.local/share/lutris/system.yml") == 'system: {}' ]] || fail "your Lutris system settings written over"
# Steam's default Proton: the newest GE-Proton, over CachyOS's; moved on to a newer GE it set; a default you picked
# kept; a game's own mapping untouched
tools=$steam/compatibilitytools.d
for v in GE-Proton11-9 GE-Proton11-12; do
    mkdir -p "$tools/$v-x86_64"
    printf '"compatibilitytools"\n{\n\t"compat_tools"\n\t{\n\t\t"%s-x86_64" // Internal name\n\t\t{\n\t\t}\n\t}\n}\n' "$v" \
        >"$tools/$v-x86_64/compatibilitytool.vdf"
    echo "$(($(date +%s) - 7 * 86400)) $v" >"$tools/$v-x86_64/version"  # (out a week: past the 3 days' wait)
done
cv=$steam/config/config.vdf
mkdir -p "${cv%/*}"
mapping() {  # mapping <default's name>: a config.vdf with Steam Play's default and a game's own
    printf '"InstallConfigStore"\n{\n\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n\t\t\t\t"CompatToolMapping"\n\t\t\t\t{\n\t\t\t\t\t"0"\n\t\t\t\t\t{\n\t\t\t\t\t\t"name"\t\t"%s"\n\t\t\t\t\t\t"config"\t\t""\n\t\t\t\t\t\t"priority"\t\t"75"\n\t\t\t\t\t}\n\t\t\t\t\t"100"\n\t\t\t\t\t{\n\t\t\t\t\t\t"name"\t\t"proton_9"\n\t\t\t\t\t\t"config"\t\t""\n\t\t\t\t\t\t"priority"\t\t"250"\n\t\t\t\t\t}\n\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n}\n' "$1" >"$cv"
}
default() { sed -n '/^\t\t\t\t\t"0"$/,/^\t\t\t\t\t}$/s/^\t\t\t\t\t\t"name"\t\t"\(.*\)"$/\1/p' "$cv"; }
mapping proton-cachyos-slr
HOME=$home python3 "$here/.local/bin/game-hdr" --install >/dev/null
[[ $(default) == GE-Proton11-12-x86_64 ]] || fail "Steam's default not moved to the newest GE-Proton: $(default)"
grep -q '"name"		"proton_9"' "$cv" || fail "a game's own Proton changed"
mkdir -p "$tools/GE-Proton11-17-x86_64"
sed 's/11-9/11-17/' "$tools/GE-Proton11-9-x86_64/compatibilitytool.vdf" >"$tools/GE-Proton11-17-x86_64/compatibilitytool.vdf"
cp "$tools/GE-Proton11-9-x86_64/version" "$tools/GE-Proton11-17-x86_64/"
HOME=$home python3 "$here/.local/bin/game-hdr" --install >/dev/null
[[ $(default) == GE-Proton11-17-x86_64 ]] || fail "the default it set not moved on to a newer GE-Proton: $(default)"
mapping proton_experimental
HOME=$home python3 "$here/.local/bin/game-hdr" --install >/dev/null
[[ $(default) == proton_experimental ]] || fail "a default you picked changed: $(default)"
mapping proton-cachyos-slr
echo '{"games.hdr": false}' >"$home/.config/dots/settings.json"
HOME=$home python3 "$here/.local/bin/game-hdr" --install >/dev/null
[[ $(default) == proton-cachyos-slr ]] || fail "games.hdr off, Steam's default changed anyway"
rm "$home/.config/dots/settings.json"
# Flathub's Steam: the same launch options, this and dots-settings copied into its sandbox's home where they lead in
# there (its ~/.local/bin); its default Proton the same
fh=$t/flathub fsteam=$t/flathub/.var/app/com.valvesoftware.Steam/.local/share/Steam
mkdir -p "$fsteam/steamapps" "$fsteam/userdata/1/config"
cp "$steam/steamapps/appmanifest_100.acf" "$fsteam/steamapps/"
printf '"UserLocalConfigStore"\n{\n\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n\t\t\t\t"apps"\n\t\t\t\t{\n\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n}\n' >"$fsteam/userdata/1/config/localconfig.vdf"
HOME=$fh python3 "$here/.local/bin/game-hdr" --install
grep -qF "\"$fh/.local/bin/game-hdr %command%\"" "$fsteam/userdata/1/config/localconfig.vdf" ||
    fail "Flathub's Steam's games without it: $(cat "$fsteam/userdata/1/config/localconfig.vdf")"
for f in game-hdr dots-settings; do
    cmp -s "$here/.local/bin/$f" "$fh/.var/app/com.valvesoftware.Steam/.local/bin/$f" && [[ -x $fh/.var/app/com.valvesoftware.Steam/.local/bin/$f ]] ||
        fail "$f not copied into Flathub's Steam's sandbox"
done
# ...where there's no hyprctl: the focused screen asked of Hyprland's socket
python3 -I - "$here/.local/bin/game-hdr" "$t" <<'P' || fail "with no hyprctl, the focused screen not asked of Hyprland's socket"
import importlib.machinery, importlib.util, os, socket, sys, threading
loader = importlib.machinery.SourceFileLoader("gh", sys.argv[1])
gh = importlib.util.module_from_spec(importlib.util.spec_from_loader("gh", loader))
loader.exec_module(gh)
os.environ.update(XDG_RUNTIME_DIR=sys.argv[2], HYPRLAND_INSTANCE_SIGNATURE="sig")
os.makedirs(f"{sys.argv[2]}/hypr/sig", exist_ok=True)
server = socket.socket(socket.AF_UNIX)
server.bind(f"{sys.argv[2]}/hypr/sig/.socket.sock")
server.listen()
def answer():
    c, _ = server.accept()
    assert c.recv(100) == b"j/monitors"
    c.sendall(b'[{"name": "DP-1", "focused": false}, {"name": "DP-2", "focused": true}]')
    c.close()
threading.Thread(target=answer, daemon=True).start()
gh.shutil.which = lambda name: None
assert gh.focused_screen() == "DP-2", gh.focused_screen
P
# --epic: the Epic Flatpak, installed: this, dots-settings and the shim in its data folder (the shim marked egl-umu-shim:
# its hook takes a `proton` without the mark for a Proton of its own), its settings set; not installed: nothing
eh=$t/epichome ed=$t/epichome/.var/app/com.epicgames.launcher/data/agros
mkdir -p "$eh" "$t/epicbin"
printf '#!/bin/sh\necho "$*" >>%q\n[ "$1 $2" != "info com.epicgames.launcher" ] || [ -n "$EPIC" ]\n' "$t/epic-calls" >"$t/epicbin/flatpak"
chmod +x "$t/epicbin/flatpak"
HOME=$eh XDG_RUNTIME_DIR=$t/run PATH=$t/epicbin:$PATH python3 "$here/.local/bin/game-hdr" --epic
[[ ! -e $ed && $(grep -c override "$t/epic-calls") == 0 ]] || fail "--epic did something with no Epic Flatpak"
EPIC=1 HOME=$eh XDG_RUNTIME_DIR=$t/run PATH=$t/epicbin:$PATH python3 "$here/.local/bin/game-hdr" --epic
cmp -s "$here/.local/bin/game-hdr" "$ed/game-hdr" && cmp -s "$here/.local/bin/dots-settings" "$ed/dots-settings" &&
    [[ -x $ed/egl-shim ]] && grep -q egl-umu-shim "$ed/egl-shim" && bash -n "$ed/egl-shim" ||
    fail "--epic: its files not in the Flatpak's data folder, or the shim unmarked or broken"
grep -qxF "override --user --env=EGL_UMU_SHIM=$ed/egl-shim --env=EGL_PROTON_PIN=GE-Proton --filesystem=xdg-config/dots:ro --filesystem=xdg-run/hypr:ro --filesystem=xdg-run/agros-last-input:ro --filesystem=~/Games:create --filesystem=/run/media --filesystem=/mnt com.epicgames.launcher" "$t/epic-calls" ||
    fail "--epic: the Flatpak's settings not set: $(grep override "$t/epic-calls")"
echo "ok game-hdr"
