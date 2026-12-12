#!/usr/bin/env bash
# The installed Steam games the bar's Steam menu keeps: fully installed ones from every library (a second drive's too),
# Steam's tools and half-downloaded games left out, a name with quotes read whole; no Steam at all: null (the menu
# hides nothing), and Flathub's Steam read when it's the only one (as a module too: libraries(), games())
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
run() { HOME=$t python3 -I "$here/.local/bin/steam-installed-games"; }
manifest() { printf '"AppState"\n{\n\t"appid"\t\t"%s"\n\t"name"\t\t"%s"\n\t"StateFlags"\t\t"%s"\n}\n' "$2" "$3" "$4" >"$1/appmanifest_$2.acf"; }
[[ $(run) == null ]] || fail "no Steam: $(run)"
flat=$t/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps
mkdir -p "$flat"
manifest "$flat" 7 "Flathub Game" 4
[[ $(run) == '["Flathub Game"]' ]] || fail "Flathub's Steam: $(run)"
# Its library list names its own folder as the sandbox sees it (~/.local/share/Steam), not there outside it
printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' "$t/.local/share/Steam" >"$flat/libraryfolders.vdf"
[[ $(run) == '["Flathub Game"]' ]] || fail "Flathub's Steam with its library list: $(run)"
# As the module the other scripts load (game-hdr, nvidia-shader-fix, agros-drives): Flathub's folder and a library of
# its in a folder named with a pattern's characters among libraries(), that one's games read
fodd="$t/Flat [SSD]"; mkdir -p "$fodd/steamapps"; manifest "$fodd/steamapps" 9 "Flat Bracketed" 4
printf '\t"1"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n' "$fodd" >>"$flat/libraryfolders.vdf"
HOME=$t python3 -I - "$here/.local/bin/steam-installed-games" "$t" <<'P2'
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("steam", sys.argv[1])
steam = importlib.util.module_from_spec(importlib.util.spec_from_loader("steam", loader))
loader.exec_module(steam)
flat = f"{sys.argv[2]}/.var/app/com.valvesoftware.Steam/.local/share/Steam"
assert steam.STEAM == flat and {flat, f"{sys.argv[2]}/Flat [SSD]"} <= set(steam.libraries()), steam.libraries()
assert ("9", "Flat Bracketed", 4) in steam.games(), list(steam.games())
# (and not the system's: no wrapper from /usr/lib/agros put in its launch options, its sandbox doesn't see it)
assert steam.SYSTEM is None, steam.SYSTEM
P2
[[ $(run) == '["Flat Bracketed", "Flathub Game"]' ]] || fail "Flathub's Steam with a library in a [ ] folder: $(run)"
# ...reached by ~/.local/share/Steam, a link to it (AgrOS's, for Lutris's and umu's Protons): still Flathub's, its
# games once
mkdir -p "$t/.local/share" && ln -s "$t/.var/app/com.valvesoftware.Steam/.local/share/Steam" "$t/.local/share/Steam"
[[ $(run) == '["Flat Bracketed", "Flathub Game"]' ]] || fail "Flathub's Steam by its link: $(run)"
HOME=$t python3 -I - "$here/.local/bin/steam-installed-games" <<'P2'
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("steam", sys.argv[1])
steam = importlib.util.module_from_spec(importlib.util.spec_from_loader("steam", loader))
loader.exec_module(steam)
assert steam.SYSTEM is None, steam.SYSTEM
assert len(steam.libraries()) == 2, steam.libraries()
P2
rm "$t/.local/share/Steam"
steam=$t/.local/share/Steam/steamapps other=$t/drive/steamapps
mkdir -p "$steam" "$other"
printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n\t"1"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' \
    "$t/.local/share/Steam" "$t/drive" >"$steam/libraryfolders.vdf"
manifest "$steam" 1 "Half-Life" 4
manifest "$steam" 2 "Proton 9.0" 4
manifest "$steam" 3 "Updating" 1030
manifest "$other" 4 'The \"Quoted\" Game' 6
manifest "$other" 5 "Steam Linux Runtime 3.0 (sniper)" 4
want='["Half-Life", "The \"Quoted\" Game", "Updating"]'
# (1030: an installed game downloading an update, still installed; 1 alone: not yet)
manifest "$steam" 6 "Not Yet" 1
[[ $(run) == "$want" ]] || fail "got $(run), want $want"
# A library path that isn't UTF-8 (a byte no encoding has): the rest still read, not a traceback and no list
printf '\t"2"\n\t{\n\t\t"path"\t\t"/run/media/dr\x81ve"\n\t}\n' >>"$steam/libraryfolders.vdf"
[[ $(run 2>&1) == "$want" ]] || fail "an odd byte in the library list: got $(run 2>&1), want $want"
# A library in a folder named with a pattern's characters ("Games [SSD]"): its games read all the same
odd="$t/Games [SSD]"; mkdir -p "$odd/steamapps"; manifest "$odd/steamapps" 8 "Bracketed" 4
printf '\t"3"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n' "$odd" >>"$steam/libraryfolders.vdf"
want='["Bracketed", "Half-Life", "The \"Quoted\" Game", "Updating"]'
[[ $(run 2>&1) == "$want" ]] || fail "a library in a folder with [ ] in its name: got $(run 2>&1), want $want"
echo "ok steam-installed-games"
