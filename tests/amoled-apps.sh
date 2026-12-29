#!/usr/bin/env bash
# AMOLED black in the apps (amoled-apps, config.json's theme.postHook): in dark mode with look.amoled on (or unset),
# a file scheme of the backgrounds black and the surfaces on them darkened (Qt.darker's 1.7, as the shell's), the
# other colours kept, switched to with `caelestia scheme set` in a throwaway state folder (the real state is never
# touched: its theme.lock is held while the hook runs, and the black scheme is dark-only and one flavour), so the
# terminal's background ends solid; light mode, or AMOLED off: nothing switched
# `caelestia` a stand-in here, recording what it's given, holding theme.lock while it runs the post hook again, as
# 2.0.0's applySync does (an inner run on the real state would wait on that lock for good, and `timeout` ends it)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
grep -q '"postHook": "~/.local/bin/amoled-apps"' "$here/.config/caelestia/config.json" || fail "config.json doesn't run amoled-apps after theming"
mkdir -p "$t/bin" "$t/home/.config/dots"
cat >"$t/bin/caelestia" <<'F'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >>"$OUT"
[[ $1 == scheme && $2 == set ]] || exit 0
name= flavour= mode=
while (($#)); do case $1 in -n) name=$2; shift 2;; -f) flavour=$2; shift 2;; -m) mode=$2; shift 2;; *) shift;; esac; done
config=${XDG_CONFIG_HOME:-$HOME/.config} state=${XDG_STATE_HOME:-$HOME/.local/state}
f=$config/caelestia/schemes/$name/$flavour/$mode.txt
if [[ -f $f ]]; then cp "$f" "$OUT.scheme"; fi  # (a built-in scheme like dynamic: no file, its colours are this run's)
colours=$(if [[ -n $f && -f $f ]]; then python3 -c 'import json,sys; print(json.dumps({l.split()[0]: l.split()[1] for l in open(sys.argv[1]) if l.split()}))' "$f"; else printf '%s' "$SCHEME_COLOURS"; fi)
surface=$(python3 -c 'import json,os,sys; d = {l.split()[0]: l.split()[1] for l in open(sys.argv[1]) if l.split()} if sys.argv[1] else json.loads(os.environ["SCHEME_COLOURS"]); print(d["surface"])' "$f")
mkdir -p "$state/caelestia"
printf '{"name": "%s", "flavour": "%s", "mode": "%s"}\n' "$name" "$flavour" "$mode" >"$state/caelestia/scheme.json"
printf '\x1b]10;rgb:ff/ff/ff\x1b\\\x1b]11;rgb:%s/%s/%s\x1b\\' "${surface:0:2}" "${surface:2:2}" "${surface:4:2}" >"$state/caelestia/sequences.txt"
exec 9>"$state/caelestia/theme.lock"; flock 9
timeout 30 env SCHEME_NAME="$name" SCHEME_FLAVOUR="$flavour" SCHEME_MODE="$mode" SCHEME_COLOURS="$colours" "$AGROS_HERE/.local/bin/amoled-apps"
F
chmod +x "$t/bin/caelestia"
colours='{"background":"0d0e12","surface":"0d0e12","surfaceContainerLow":"1a1b20","surfaceContainer":"1e1f25","surfaceBright":"333333","primary":"b4c5ff"}'
colours_amoled='{"background":"000000","surface":"000000","surfaceContainerLow":"000000","surfaceContainer":"121216","surfaceBright":"1e1e1e","primary":"b4c5ff"}'
run() { rm -f "$t/out" "$t/out.scheme"; HOME=$t/home XDG_CONFIG_HOME=$t/home/.config PATH=$t/bin:$PATH AGROS_HERE=$here OUT=$t/out \
    SCHEME_MODE=$1 SCHEME_NAME=${2:-dynamic} SCHEME_FLAVOUR=tonalspot SCHEME_COLOURS=${3:-$colours} "$here/.local/bin/amoled-apps"; }
mkdir -p "$t/home/.local/state/caelestia"
printf '{"name": "dynamic", "flavour": "tonalspot", "mode": "dark"}\n' >"$t/home/.local/state/caelestia/scheme.json"
printf '\x1b]11;rgb:0d/0e/12\x1b\\' >"$t/home/.local/state/caelestia/sequences.txt"
# (the real state folder's theme.lock held while the first run switches: the old code switched on the real state and
# waited on that lock for good. The stand-in's own lock, above, is on the throwaway state the new code uses)
lock=$t/home/.local/state/caelestia/theme.lock; rm -f "$t/lock-held"
( exec 9>"$lock"; flock 9; touch "$t/lock-held"; sleep 30 ) & holder=$!
for _ in {1..50}; do [[ -e $t/lock-held ]] && break; sleep 0.1; done
[[ -e $t/lock-held ]] || { kill "$holder" 2>/dev/null; fail "the theme.lock holder did not take the lock"; }
export t here; export -f run
timeout 30 bash -c 'run dark dynamic "$1"' _ "$colours" || { kill "$holder" 2>/dev/null; fail "dark mode with the real theme.lock held did not end"; }
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null || true
[[ -f $t/out ]] || fail "unset AMOLED in dark mode: the black scheme not switched to"
[[ $(cat "$t/out") == "scheme set -n agros-amoled -f tonalspot -m dark" ]] ||
    fail "not switched to the black scheme once, or switched again as it: $(cat "$t/out")"
s=$t/out.scheme
[[ -f $s ]] || fail "the black scheme not written"
grep -qx 'background 000000' "$s" && grep -qx 'surface 000000' "$s" && grep -qx 'surfaceContainerLow 000000' "$s" &&
    grep -qx 'surfaceContainer 121216' "$s" && grep -qx 'surfaceBright 1e1e1e' "$s" && grep -qx 'primary b4c5ff' "$s" ||
    fail "the black scheme's colours not the shell's AMOLED ones (or kept ones changed): $(cat "$s")"
[[ ! -e $t/home/.config/caelestia/schemes/agros-amoled ]] ||
    fail "the black scheme left in the scheme lists: $(find "$t/home/.config/caelestia/schemes" 2>/dev/null)"
[[ $(cat "$t/home/.local/state/caelestia/scheme.json") == '{"name": "dynamic", "flavour": "tonalspot", "mode": "dark"}' ]] ||
    fail "the real scheme.json changed: $(cat "$t/home/.local/state/caelestia/scheme.json")"
[[ $(cat "$t/home/.local/state/caelestia/sequences.txt") == $'\e]10;rgb:ff/ff/ff\e\\\e]11;rgba:00/00/00/ff\e\\' ]] ||
    fail "the terminal's background not solid black: $(cat "$t/home/.local/state/caelestia/sequences.txt")"
# (already the black scheme: not switched again)
run dark agros-amoled "$colours_amoled"
[[ ! -e $t/out ]] || fail "already black: switched again: $(cat "$t/out")"
echo '{"look.amoled": false}' >"$t/home/.config/dots/settings.json"
run dark
[[ ! -e $t/out ]] || fail "AMOLED off: switched to the black scheme: $(cat "$t/out")"
echo '{"look.amoled": true}' >"$t/home/.config/dots/settings.json"
run light
[[ ! -e $t/out ]] || fail "light mode: switched to the black scheme"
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
# (the real caelestia, 2.0.0's, when installed: a dark scheme set with AMOLED on ends within a time limit, scheme.json
# keeps its name, light mode still works, and a themed app file has the black background. A built-in scheme, not
# dynamic: that needs a wallpaper, which this home has none of)
cli=$(pacman -Q caelestia-cli 2>/dev/null) || cli=
if [[ -x /usr/bin/caelestia && -n $cli ]] && (($(vercmp "${cli#* }" 2.0.0) >= 0)); then
    r=$t/real; mkdir -p "$r/.local/bin" "$r/.config/dots" "$r/.config/caelestia"
    cp "$here/.local/bin/amoled-apps" "$r/.local/bin/amoled-apps"
    printf '{"theme": {"postHook": "%s/.local/bin/amoled-apps"}}\n' "$r" >"$r/.config/caelestia/config.json"
    echo '{"look.amoled": true}' >"$r/.config/dots/settings.json"
    HOME=$r XDG_CONFIG_HOME=$r/.config XDG_STATE_HOME=$r/.local/state timeout 120 /usr/bin/caelestia scheme set -n caelestia -f default -m dark >/dev/null ||
        fail "the real caelestia's dark scheme set with AMOLED on did not end"
    [[ $(jq -r .name "$r/.local/state/caelestia/scheme.json") == caelestia ]] ||
        fail "the real scheme.json not the scheme set: $(cat "$r/.local/state/caelestia/scheme.json")"
    grep -qi '000000' "$r/.config/gtk-4.0/gtk.css" ||
        fail "the themed GTK file has no black background: $(grep -i 'background' "$r/.config/gtk-4.0/gtk.css" | head -3)"
    HOME=$r XDG_CONFIG_HOME=$r/.config XDG_STATE_HOME=$r/.local/state timeout 60 /usr/bin/caelestia scheme set -m light >/dev/null ||
        fail "the real caelestia's scheme set -m light did not work after the black scheme"
else
    skipped "no real caelestia 2.0.0: the black scheme not run through it"
fi
echo "ok amoled-apps"
