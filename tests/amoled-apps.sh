#!/usr/bin/env bash
# AMOLED black in the apps (amoled-apps, cli.json's theme.postHook): in dark mode with look.amoled on (or unset),
# Caelestia's theming run again with the backgrounds black and the surfaces on them darkened (Qt.darker's 1.7, as the
# shell's), the terminal's background solid, the other colours kept, without its lock or the hook itself; light mode, or AMOLED off: nothing run.
# Caelestia's command a stand-in here, recording what it's given
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
grep -q '"postHook": "~/.local/bin/amoled-apps"' "$here/.config/caelestia/cli.json" || fail "cli.json doesn't run amoled-apps after theming"
mkdir -p "$t/py/caelestia/utils" "$t/home/.config/dots"
: >"$t/py/caelestia/__init__.py"
: >"$t/py/caelestia/utils/__init__.py"
cat >"$t/py/caelestia/utils/theme.py" <<'P'
import fcntl, json, os
def get_config():
    return {"theme": {"postHook": "~/.local/bin/amoled-apps", "enableGtk": False}, "record": {}}
def gen_sequences(colours):
    return f"\x1b]10;rgb:ff/ff/ff\x1b\\\x1b]11;rgb:{colours['surface'][0:2]}/{colours['surface'][2:4]}/{colours['surface'][4:6]}\x1b\\"
def sync_papirus_colors(hex_color):  # (the folder icons: sudo -n papirus-folders, from apply_gtk)
    with open(os.environ["OUT"] + ".folders", "a") as f:
        f.write(hex_color + "\n")
def apply_colours(colours, mode):
    fcntl.flock(0, fcntl.LOCK_EX | fcntl.LOCK_NB)  # (would fail here, as the calling run holds it)
    sync_papirus_colors(colours["primary"])
    with open(os.environ["OUT"], "w") as f:
        json.dump({"colours": colours, "mode": mode, "config": get_config(), "terms": gen_sequences(colours)}, f)
P
colours='{"background":"0d0e12","surface":"0d0e12","surfaceContainerLow":"1a1b20","surfaceContainer":"1e1f25","surfaceBright":"333333","primary":"b4c5ff"}'
run() { rm -f "$t/out"; HOME=$t/home XDG_CONFIG_HOME=$t/home/.config OUT=$t/out PYTHONPATH=$t/py SCHEME_MODE=$1 SCHEME_COLOURS=$colours "$here/.local/bin/amoled-apps"; }
run dark
[[ -f $t/out ]] || fail "unset AMOLED in dark mode: the apps not themed again"
got=$(jq -c '[.colours.background, .colours.surface, .colours.surfaceContainerLow, .colours.surfaceContainer, .colours.surfaceBright, .colours.primary, .mode, .config.theme.postHook, .config.theme.enableGtk]' "$t/out")
[[ $got == '["000000","000000","000000","121216","1e1e1e","b4c5ff","dark",null,false]' ]] ||
    fail "the apps' colours not the shell's AMOLED ones, or the hook run again / its settings lost: $got"
[[ $(jq -r .terms "$t/out") == $'\e]10;rgb:ff/ff/ff\e\\\e]11;rgba:00/00/00/ff\e\\' ]] ||
    fail "the terminal's background not solid black: $(jq .terms "$t/out")"
# (the folder icons' colour, papirus-folders through sudo, left to the run that called this: its primary colour the
# same, and a second papirus-folders ran at each scheme change)
[[ ! -e $t/out.folders ]] || fail "the folder icons recoloured again: $(cat "$t/out.folders")"
echo '{"look.amoled": false}' >"$t/home/.config/dots/settings.json"
run dark
[[ ! -e $t/out ]] || fail "AMOLED off: the apps themed black anyway"
echo '{"look.amoled": true}' >"$t/home/.config/dots/settings.json"
run light
[[ ! -e $t/out ]] || fail "light mode: the apps themed black"
# VSCodium: AMOLED on, its main backgrounds black and pop-ups a shade above, in its settings.json beside what's there (a
# colour you set yourself kept, not taken over); off, those taken out, yours and the rest left; not plain JSON
# (comments), not touched
v=$t/home/.config/VSCodium/User
mkdir -p "$v"
printf '{\n    "update.mode": "none",\n    "workbench.colorCustomizations": {"editor.background": "#101010", "foo": "#123456"}\n}\n' >"$v/settings.json"
echo '{"look.amoled": true}' >"$t/home/.config/dots/settings.json"
run dark
got=$(jq -c '[.["update.mode"], .["workbench.colorCustomizations"]["editor.background"], .["workbench.colorCustomizations"]["sideBar.background"], .["workbench.colorCustomizations"]["menu.background"], .["workbench.colorCustomizations"].foo]' "$v/settings.json")
[[ $got == '["none","#101010","#000000","#0e0e10","#123456"]' ]] || fail "VSCodium not black beside your settings (yours kept): $got"
run light
got=$(jq -c '[.["update.mode"], .["workbench.colorCustomizations"]]' "$v/settings.json")
[[ $got == '["none",{"editor.background":"#101010","foo":"#123456"}]' ]] || fail "AMOLED off, VSCodium's black not taken out (or yours lost): $got"
# (a settings.json linked to a dotfiles copy: that copy written, the link and its mode kept)
mv "$v/settings.json" "$t/vs-copy.json" && chmod 600 "$t/vs-copy.json" && ln -s "$t/vs-copy.json" "$v/settings.json"
run dark
[[ -L $v/settings.json && $(stat -c %a "$t/vs-copy.json") == 600 ]] && jq -e '.["workbench.colorCustomizations"]["sideBar.background"] == "#000000"' "$t/vs-copy.json" >/dev/null ||
    fail "VSCodium's linked settings.json replaced by a file, or its copy not written / its mode lost: $(ls -l "$v" "$t/vs-copy.json")"
rm "$v/settings.json"
printf '{\n    // mine\n    "update.mode": "none"\n}\n' >"$v/settings.json"; cp "$v/settings.json" "$t/vs.orig"
run dark
cmp -s "$v/settings.json" "$t/vs.orig" || fail "VSCodium's settings with comments rewritten: $(cat "$v/settings.json")"
# LibreWolf: AMOLED on, each profile's userChrome.css/userContent.css given the black block and user.js the pref that
# loads them, beside yours; again, nothing doubled; off, the block taken out and yours left; an end mark edited away,
# the file left alone
p=$t/home/.config/librewolf/librewolf/abc.default-release
mkdir -p "$p/chrome"
: >"$p/prefs.js"
printf '/* mine */\n#nav-bar { padding: 1px; }' >"$p/chrome/userChrome.css"
echo 'user_pref("mine", 1);' >"$p/user.js"
echo '{"look.amoled": true}' >"$t/home/.config/dots/settings.json"
run dark
run dark
grep -q '^#nav-bar { padding: 1px; }$' "$p/chrome/userChrome.css" && [[ $(grep -c -- '--toolbar-background-color: #000 !important' "$p/chrome/userChrome.css") == 1 ]] ||
    fail "LibreWolf's userChrome.css not black beside yours (once): $(cat "$p/chrome/userChrome.css")"
grep -q -- '--newtab-background-color: #000 !important' "$p/chrome/userContent.css" || fail "LibreWolf's new tab page not black"
grep -qx 'user_pref("mine", 1);' "$p/user.js" && [[ $(grep -c 'legacyUserProfileCustomizations.stylesheets", true' "$p/user.js") == 1 ]] ||
    fail "LibreWolf's user.js without the stylesheets pref (once), or yours lost: $(cat "$p/user.js")"
run light
[[ $(cat "$p/chrome/userChrome.css") == $'/* mine */\n#nav-bar { padding: 1px; }' && $(cat "$p/user.js") == 'user_pref("mine", 1);' &&
    ! -s $p/chrome/userContent.css ]] ||
    fail "AMOLED off, LibreWolf's black not taken out (or yours lost): $(cat "$p/chrome/userChrome.css" "$p/user.js")"
run dark
sed -i '/amoled-apps: end/d' "$p/chrome/userChrome.css"; cp "$p/chrome/userChrome.css" "$t/uc.orig"
run light
cmp -s "$p/chrome/userChrome.css" "$t/uc.orig" || fail "LibreWolf's userChrome.css with its end mark gone rewritten"
# --librewolf (agros-welcome, a new profile): LibreWolf's part alone, by the mode Caelestia's scheme is in now
q=$t/home/.config/librewolf/librewolf/new.default
mkdir -p "$q" "$t/home/.local/state/caelestia"
: >"$q/prefs.js"
lw() { echo "{\"mode\": \"$1\"}" >"$t/home/.local/state/caelestia/scheme.json"; HOME=$t/home XDG_CONFIG_HOME=$t/home/.config XDG_STATE_HOME='' "$here/.local/bin/amoled-apps" --librewolf; }
lw dark
grep -q -- '--toolbar-background-color: #000' "$q/chrome/userChrome.css" 2>/dev/null || fail "--librewolf in dark mode: the new profile not black"
lw light
! grep -q -- '--toolbar-background-color' "$q/chrome/userChrome.css" || fail "--librewolf in light mode: the profile left black"
# Thunar's bar over the trash (GTK's info bar, which Caelestia's thunar.css leaves grey-blue): after each theming, the
# scheme's colours (black with AMOLED), once; a GTK set Caelestia doesn't theme (no thunar.css) left alone
g=$t/home/.config/gtk-3.0
mkdir -p "$g"
echo '.thunar.background { background: #0d0e12; }' >"$g/thunar.css"
echo '{"look.amoled": true}' >"$t/home/.config/dots/settings.json"
run dark
run dark
[[ $(grep -c 'infobar > revealer > box' "$g/thunar.css") == 1 ]] && grep -q 'background-color: #000000;' "$g/thunar.css" &&
    grep -q '^.thunar.background' "$g/thunar.css" && grep -q 'padding: 8px 6px 0 16px;' "$g/thunar.css" && grep -q 'padding-bottom: 4px;' "$g/thunar.css" ||
    fail "Thunar's bar over the trash not black (once, beside Caelestia's), or its buttons on the edge, or the status bar padded: $(cat "$g/thunar.css")"
run light
[[ $(grep -c 'infobar > revealer > box' "$g/thunar.css") == 1 ]] && grep -q 'background-color: #1a1b20;' "$g/thunar.css" ||
    fail "AMOLED off, Thunar's bar not in the scheme's own colours: $(cat "$g/thunar.css")"
[[ ! -e $t/home/.config/gtk-4.0/thunar.css ]] || fail "a thunar.css made where Caelestia wrote none"
# LocalSend (which Caelestia doesn't theme): AMOLED on, dark and its black OLED colours, its settings file made if
# missing and yours kept beside; off, the scheme's primary as its custom colour (its ARGB number, as text); a colour you
# picked in it since, kept. Its Flatpak's settings (flatpak-apps); the package's in a home not moved yet
ls=$t/home/.var/app/org.localsend.localsend_app/data/org.localsend.localsend_app/shared_preferences.json
echo '{"look.amoled": true}' >"$t/home/.config/dots/settings.json"
run dark
got=$(jq -c '[.["flutter.ls_theme"], .["flutter.ls_color"]]' "$ls")
[[ $got == '["dark","oled"]' ]] || fail "AMOLED on, LocalSend not dark and black: $got"
jq -c '. + {"flutter.ls_alias": "Mine"}' "$ls" >"$t/ls.json" && mv "$t/ls.json" "$ls"
echo '{"look.amoled": false}' >"$t/home/.config/dots/settings.json"
run dark
got=$(jq -c '[.["flutter.ls_alias"], .["flutter.ls_color"], .["flutter.ls_custom_color"]]' "$ls")
[[ $got == "[\"Mine\",\"custom\",\"$((0xFFB4C5FF))\"]" ]] || fail "AMOLED off, LocalSend not in the scheme's primary (or its settings lost): $got"
jq -c '. + {"flutter.ls_color": "yaru"}' "$ls" >"$t/ls.json" && mv "$t/ls.json" "$ls"
run light
got=$(jq -c '[.["flutter.ls_color"], .["flutter.ls_theme"]]' "$ls")
[[ $got == '["yaru","light"]' ]] || fail "LocalSend's colour you picked taken over, or not light with the scheme: $got"
mv "$t/home/.var/app/org.localsend.localsend_app" "$t/flat-ls"; mkdir -p "$t/home/.local/share/org.localsend.localsend_app"
run dark
[[ $(jq -r '.["flutter.ls_theme"]' "$t/home/.local/share/org.localsend.localsend_app/shared_preferences.json") == dark &&
    ! -e $t/home/.var/app/org.localsend.localsend_app ]] || fail "LocalSend's package settings, in a home not moved yet, not themed"
# Obsidian: each vault (its obsidian.json) gets the scheme as a snippet, turned on once beside yours (off since, stays
# off); AMOLED's black in it; no vault, nothing
o=$t/home/.config/obsidian n=$t/notes
mkdir -p "$o" "$n/.obsidian"
printf '{"vaults":{"a1":{"path":"%s","open":true}}}\n' "$n" >"$o/obsidian.json"
echo '{"enabledCssSnippets":["mine"],"theme":"obsidian"}' >"$n/.obsidian/appearance.json"
echo '{"look.amoled": true}' >"$t/home/.config/dots/settings.json"
run dark
grep -q -- '--background-primary: #000000;' "$n/.obsidian/snippets/agros-caelestia.css" &&
    grep -q -- '--color-accent: #b4c5ff;' "$n/.obsidian/snippets/agros-caelestia.css" ||
    fail "Obsidian's snippet not the scheme's colours with AMOLED's black: $(cat "$n/.obsidian/snippets/agros-caelestia.css")"
[[ $(jq -c '[.enabledCssSnippets, .theme]' "$n/.obsidian/appearance.json") == '[["mine","agros-caelestia"],"obsidian"]' ]] ||
    fail "Obsidian's snippet not turned on beside yours: $(cat "$n/.obsidian/appearance.json")"
echo '{"enabledCssSnippets":["mine"]}' >"$n/.obsidian/appearance.json"
echo '{"look.amoled": false}' >"$t/home/.config/dots/settings.json"
run dark
grep -q -- '--background-primary: #0d0e12;' "$n/.obsidian/snippets/agros-caelestia.css" ||
    fail "AMOLED off, Obsidian's snippet not the scheme's own colours"
[[ $(jq -c .enabledCssSnippets "$n/.obsidian/appearance.json") == '["mine"]' ]] || fail "Obsidian's snippet you turned off, turned on again"
# (a vault its Flatpak knows, flatpak-apps': themed too)
fo=$t/home/.var/app/md.obsidian.Obsidian/config/obsidian n2=$t/notes2
mkdir -p "$fo" "$n2/.obsidian" && printf '{"vaults":{"b2":{"path":"%s"}}}\n' "$n2" >"$fo/obsidian.json"
run dark
[[ -s $n2/.obsidian/snippets/agros-caelestia.css && -s $n/.obsidian/snippets/agros-caelestia.css ]] ||
    fail "a vault Obsidian's Flatpak knows not themed, or the package's lost"
echo "ok amoled-apps"
