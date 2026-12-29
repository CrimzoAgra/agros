#!/usr/bin/env bash
# The Caelestia overlay against the installed Caelestia (and its main, fetched), in a throwaway home: every patch still
# fits, runs at once don't lose the folder, one failing patch skips only itself, a broken patch.py leaves the shell as
# it was
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
# What a feature needs (NEEDS, NEEDS_ALL) is a feature, and comes before it in FEATURES: patch.py decides on the ones
# before it only (one after it, skipped, left this one patched on top of what it never made; a name that isn't one
# crashed patch.py half-way)
bad=$(python3 -I - "$here/.local/share/caelestia-overlay/patch.py" <<'P'
import sys
code = open(sys.argv[1], encoding="utf-8").read()
g = {"__file__": sys.argv[1]}
exec(compile(code[:code.index('if sys.argv[1:] == ["--list"]')], sys.argv[1], "exec"), g)
order = [f.__name__ for _, f in g["FEATURES"]]
for table in ("NEEDS", "NEEDS_ALL"):
    for k, needs in g[table].items():
        for n in (k, *needs):
            if n not in order:
                print(f"{table}: {n} isn't a feature")
        for n in needs:
            if n in order and k in order and order.index(n) > order.index(k):
                print(f"{table}: {k} needs {n}, which comes after it")
P
)
[[ -z $bad ]] || fail "patch.py's dependencies: $bad"
[[ -d /etc/xdg/quickshell/caelestia ]] || { echo "skip caelestia-overlay (Caelestia not installed)"; exit 0; }
# node there but not starting, said: the checks below that run QML's JavaScript in it read its output and its errors
# into a variable, and the first one stopped the test with nothing said (errexit; Arch's nodejs before its rebuild on a
# new simdjson, 2026-12-08: libsimdjson.so.37 gone)
! command -v node >/dev/null || err=$(node -e '' 2>&1) || fail "node doesn't start: $err"
run() { HOME=$t XDG_STATE_HOME=$t/state PATH=$t/bin:$PATH DOTS_SETTINGS=$t/bin/dots-settings "$here/.local/bin/caelestia-overlay" 2>&1; }
mkdir -p "$t/.local/share" "$t/bin"
# Your Settings app choices don't reach the test: every feature on, unless $t/off names one
cat >"$t/bin/dots-settings" <<S
#!/bin/sh
if [ -s "$t/off" ]; then echo "{\"caelestia.\$(cat "$t/off")\": false}"; else echo "{}"; fi
S
chmod +x "$t/bin/dots-settings"
# The broken patches below are on purpose: their warnings mustn't reach your desktop
printf '#!/bin/sh\nexit 0\n' >"$t/bin/notify-send"; chmod +x "$t/bin/notify-send"
cp -R "$here/.local/share/caelestia-overlay" "$t/.local/share/"
dst=$t/.config/quickshell/caelestia skipped=$t/state/caelestia-overlay-skipped

out=$(run) || fail "overlay failed: $(tail -3 <<<"$out")"
grep -q '^WARNING\|Traceback' <<<"$out" && fail "patches no longer fit: $(grep '^WARNING' <<<"$out")"
[[ -d $dst && ! -s $skipped ]] || fail "not installed"
# A critical battery (and the session menu's Hibernate) hibernates where the system can, else suspends: the command both
# run, with a systemctl whose hibernate works or is refused as logind refuses it without swap
battery=$(find "$dst" -name BatteryMonitor.qml -type f)
sleep_cmd=$(sed -n 's/^ *onTriggered: Quickshell.execDetached(\["sh", "-c", "\(.*\)"\])$/\1/p' "$battery")
[[ -n $sleep_cmd ]] || fail "a critical battery doesn't run the hibernate-or-suspend command: $(grep -A3 'id: hibernateTimer' "$battery")"
grep -qF "\"$sleep_cmd\"] : Config.session.commands.hibernate" "$dst/modules/session/Content.qml" ||
    fail "the session menu's Hibernate not the same: $(grep 'commands.hibernate' "$dst/modules/session/Content.qml")"
grep -qF 'icon: String(Config.session.icons.hibernate) === "downloading" ? "bedtime"' "$dst/modules/session/Content.qml" ||
    fail "the session menu's Hibernate not a moon: $(grep 'icons.hibernate' "$dst/modules/session/Content.qml")"
grep -qF 'label.fill: icon === "bedtime" ? 0 : 1' "$dst/modules/session/Content.qml" ||
    fail "the session menu's sleep moon isn't a line one"
mkdir -p "$t/sleep-bin"
for can in 0 1; do
    printf '#!/bin/sh\necho "$1" >>"%s/slept"\n[ "$1" != hibernate ] || exit %s\n' "$t" "$can" >"$t/sleep-bin/systemctl"
    chmod +x "$t/sleep-bin/systemctl"; rm -f "$t/slept"
    PATH=$t/sleep-bin:$PATH sh -c "$sleep_cmd"
    want=hibernate; ((can == 0)) || want=$'hibernate\nsuspend'
    [[ $(cat "$t/slept") == "$want" ]] || fail "a critical battery with hibernation $( ((can == 0)) && echo working || echo refused): $(cat "$t/slept")"
done
rm -rf "$t/sleep-bin" "$t/slept"
# Caps and Num Lock's badge binds (services/Hypr.qml) made once, not again at every shell start: each key's own taken
# off first. Its eval lines run as two shell starts would, through a stand-in for Hyprland's hl: one bind of each left
hypr=$dst/services/Hypr.qml
map_form=0
grep -qF 'keys.map(key => `eval pcall(hl.unbind, ${luaString(key)}) hl.bind(${luaString(key)},' "$hypr" && map_form=1
if ((map_form)); then
    # (2.7.0: one bind made for each key of a list, that one taken off first)
    grep -qF 'const keys = ["Caps_Lock", "Num_Lock"' "$hypr" ||
        fail "the lock keys' binds not made for Caps and Num Lock: $(grep -F 'const keys' "$hypr")"
else
    for key in Caps_Lock Num_Lock; do
        grep -qF "'eval pcall(hl.unbind, \"$key\") hl.bind(\"$key\", " "$hypr" ||
            fail "the $key bind is made again at every shell start: $(grep -F "hl.bind(\"$key\"" "$hypr")"
    done
fi
if command -v lua >/dev/null; then
    if ((map_form)); then
        # (the template as patched, not a stand-in for it: each key substituted as luaString does (no key here needs its
        # escaping), flags as written, then the lines run as two shell starts would)
        evals=$(python3 -I - "$hypr" <<'P'
import re, sys
s = open(sys.argv[1], encoding="utf-8").read()
keys = re.findall(r'"([^"]+)"', re.search(r"const keys = \[([^\]]+)\]", s).group(1))
flags = re.search(r'const flags = "([^"]*)"', s).group(1)
tmpl = re.search(r"keys\.map\(key => `eval ([^`]+)`\)", s).group(1)  # (the Lua after "eval")
assert all('"' not in k and "\\" not in k for k in keys), keys
for k in keys:
    print(tmpl.replace("${luaString(key)}", '"%s"' % k).replace("${flags}", flags))
P
        )
        [[ -n $evals ]] || fail "the lock keys' template not found in $hypr"
    else
        evals=$(grep -oE "'eval [^']*'" "$hypr" | sed "s/^'eval //; s/'$//")
    fi
    left=$(EVALS=$evals lua -e '
local binds = {}
hl = { dsp = { global = function(g) return g end },
       bind = function(key) binds[#binds + 1] = key end,
       unbind = function(key) for i = #binds, 1, -1 do if binds[i] == key then table.remove(binds, i) end end end }
for _ = 1, 2 do for line in os.getenv("EVALS"):gmatch("[^\n]+") do assert(load(line))() end end
table.sort(binds); print(table.concat(binds, " "))')
    # (one of each key it binds: Caps and Num Lock, and code:66, Caps Lock by its keycode)
    [[ " $left " == *" Caps_Lock "* && " $left " == *" Num_Lock "* && " $left " == *" code:66 "* && $left == "$(tr ' ' '\n' <<<"$left" | LC_ALL=C sort -u | paste -sd' ')" ]] ||
        fail "Caps and Num Lock's binds after two shell starts: $left"
else
    skipped "no lua: Caps and Num Lock's binds not run"
fi
# The settings window titled Settings (as the launcher and the manual call it), and Search while the search's results
# show (two letters or more typed), not the page it was on
grep -qF 'title: Tr.tr("Settings — %1").arg((nexus.nState.searchText.trim().length >= 2 ? Tr.tr("Search") : PageRegistry.pages[nexus.nState.currentPageIdx].label))' \
    "$dst/modules/nexus/WindowFactory.qml" || fail "the settings window's title: $(grep -F 'title:' "$dst/modules/nexus/WindowFactory.qml")"
# The wallpapers page marks the wallpaper set: a ring and its name in the primary colour on that one, on the featured
# one, and on the folder holding it among the local ones (each one a category); the folder's page marks it too
wall=$dst/modules/nexus
grep -qx '    property bool current // caelestia-overlay: wallpaper_current (the wallpaper set)' "$wall/common/WallItem.qml" &&
    grep -qx '        visible: root.current' "$wall/common/WallItem.qml" &&
    # (2.7.0's scheme module renames actualCurrent to currentCommitted; either is the one set)
    grep -qE 'current: Wallpapers\.(actualCurrent|currentCommitted) === Quickshell.shellPath\("assets/wallpaper.webp"\)' "$wall/pages/wallandstyle/WallpaperSelect.qml" &&
    grep -qE 'current: !!modelData && Wallpapers\.(actualCurrent|currentCommitted) === modelData.path' "$wall/pages/wallandstyle/WallpaperCategory.qml" ||
    fail "the wallpaper set isn't marked on the wallpapers pages"
if command -v node >/dev/null; then
    expr=$(sed -n 's/^ *current: \(!!modelData && (modelData.parentDir === Paths.wallsdir.*\)$/\1/p' "$wall/pages/wallandstyle/WallpaperSelect.qml")
    marks=$(node -e "const Paths = { wallsdir: '/h/Pictures/Wallpapers' }, Wallpapers = { actualCurrent: '/h/Pictures/Wallpapers/cats/b.png', currentCommitted: '/h/Pictures/Wallpapers/cats/b.png' };
const r = [];
for (const modelData of [{ parentDir: '/h/Pictures/Wallpapers', path: '/h/Pictures/Wallpapers/a.png' },
                         { parentDir: '/h/Pictures/Wallpapers/cats', path: '/h/Pictures/Wallpapers/cats/a.png' },
                         { parentDir: '/h/Pictures/Wallpapers/cat', path: '/h/Pictures/Wallpapers/cat/b.png' }, null])
    r.push(Boolean($expr));
Wallpapers.actualCurrent = Wallpapers.currentCommitted = '/h/Pictures/Wallpapers/a.png';
r.push(Boolean((modelData => $expr)({ parentDir: '/h/Pictures/Wallpapers', path: '/h/Pictures/Wallpapers/a.png' })));
console.log(r.join(' '));" 2>&1)
    [[ $marks == "false true false false true" ]] || fail "the local wallpaper marked: $marks ($expr)"
else
    skipped "no node: the local wallpaper's mark not run"
fi
# The nav list's search keeps every page the search's results are on: a setting found by its key alone ("gaps": the
# Windows gaps on Wallpaper & style, labelled "Gap between windows") keeps its page there too
if command -v node >/dev/null; then
    fn=$(sed -n '/^    function matches(nav: var, text: string): bool {$/,/^    }$/p' "$dst/services/AgrosSettings.qml" | sed 's/(nav: var, text: string): bool {/(nav, text) {/')
    found=$(node -e "const pages = [{ id: 'look', groups: [{ title: 'Windows', settings: [{ key: 'caelestia-vars.windowGapsIn', label: 'Gap between windows', description: 'Pixels between tiled windows.' }] }] }];
function page(id) { return pages.find(p => p.id === id) ?? null; }
$fn
const nav = { label: 'Wallpaper & style', description: 'Wallpaper, colours', agros: ['look'] };
console.log([matches(nav, 'gaps'), matches(nav, 'tiled'), matches(nav, 'xyz'), matches(nav, '')].join(' '));" 2>&1)
    [[ $found == "true true false true" ]] || fail "the nav list's search: $found"
    grep -q 'has(s.label) || has(s.description) || has(s.key)' "$dst/modules/nexus/common/AgrosSearch.qml" ||
        fail "the search's results no longer found by key: the nav list's search to match"
else
    skipped "no node: the nav list's search not run"
fi
# The dock's popout for a pinned app with no window on this workspace: running in its tray (Lutris started at login,
# by its tray icon's id or its name) or open on another workspace, not "Pinned, not running"
menu=$dst/modules/bar/popouts/DockMenu.qml
grep -qF '(root.target?.win?.title || root.runsElsewhere || (root.target?.pinned ? qsTr("Pinned, not running") : ""))' "$menu" ||
    fail "the dock's popout says a pinned app with no window here isn't running"
if command -v node >/dev/null; then
    fn=$(sed -n '/^    function elsewhere(item: var, wins: var, tray: var): string {$/,/^    }$/p' "$menu" | sed 's/(item: var, wins: var, tray: var): string {/(item, wins, tray) {/')
    where=$(node -e "const qsTr = s => s, dock = { keyFor: id => id, windowId: ipc => ipc.class };
const DesktopEntries = { byId: id => ['net.lutris.Lutris', 'foot'].includes(id) ? { id } : null, heuristicLookup: () => null };
$fn
const lutris = { pinned: true, entry: { id: 'net.lutris.Lutris', name: 'Lutris' }, win: null };
const foot = { pinned: true, entry: { id: 'foot', name: 'Foot' }, win: null };
const away = [{ lastIpcObject: { class: 'foot', mapped: true } }];
console.log([elsewhere(lutris, [], [{ id: 'net.lutris.Lutris', title: '' }]), elsewhere(lutris, [], [{ id: 'lutris', title: 'Lutris' }]),
    elsewhere(foot, away, []), elsewhere(foot, [], [{ id: 'x', title: '' }]), elsewhere({ ...lutris, win: {} }, [], [{ id: 'net.lutris.Lutris' }]),
    elsewhere({ ...foot, pinned: false }, away, [])].join('|'));" 2>&1)
    [[ $where == "Running in the tray|Running in the tray|Open on another workspace|||" ]] || fail "the dock's popout for a pinned app running elsewhere: $where"
else
    skipped "no node: the dock's popout for an app running elsewhere not run"
fi
# The bar's reserved space changing (Hyprland has no event for it): maximised and snapped windows fitted again
grep -q 'onExclusiveZoneChanged: Quickshell.execDetached(\["hyprctl", "eval", "dots.refit_placed_soon()"\])' "$dst/modules/drawers/Exclusions.qml" ||
    fail "the bar's space changing doesn't refit windows: $(grep -A3 'anchors.left: true' "$dst/modules/drawers/Exclusions.qml")"
# The notification sidebar closes on a curve that doesn't overshoot (opens as before), and its hover edge doesn't open
# it while a pop-up shows, nor afterwards for a pointer that stayed there until it leaves (the window too)
w=$dst/modules/sidebar/Wrapper.qml i=$dst/modules/drawers/Interactions.qml
# (the shell in four windows, split_windows: the pointer's rules are Controller.qml's, Interactions.qml's moved there)
[[ -f $dst/modules/drawers/Controller.qml ]] && i=$dst/modules/drawers/Controller.qml
grep -q 'type: offsetBehavior.targetValue > 0.5 ? Anim.Emphasized : Anim.DefaultSpatial' "$w" ||
    fail "the sidebar's close curve not changed: $(grep -A6 'Behavior on offsetScale' "$w")"
{ [[ $(grep -c 'root.sidebarHoverOpens(showSidebarHover) && !screenState.sidebar' "$i") == 2 ]] &&
    grep -q 'sidebarHoverHeld = false' <<<"$(grep -A2 'if (!containsMouse) {\|function left(): void {' "$i")"; } || fail "the sidebar's hover edge not gated on pop-ups"
if command -v node >/dev/null; then
    fn=$(sed -n '/^    function sidebarHoverOpens(atEdge: bool): bool {$/,/^    }$/p' "$i" | sed 's/(atEdge: bool): bool {/(atEdge) {/')
    seq=$(node -e "let sidebarHoverHeld = false; const panels = { notifications: { height: 0 } };
$fn
const r = [];
panels.notifications.height = 120; r.push(sidebarHoverOpens(true));  // a pop-up showing, at the edge
panels.notifications.height = 0; r.push(sidebarHoverOpens(true));    // it's gone, the pointer still there
r.push(sidebarHoverOpens(false));                                    // the pointer leaves the edge
r.push(sidebarHoverOpens(true));                                     // and comes back
console.log(r.join(' '));")
    [[ $seq == "false false false true" ]] || fail "the sidebar's hover edge with a pop-up: $seq (want: false false false true)"
else
    skipped "no node: the sidebar's hover edge not run"
fi
# ...let go of wherever the pointer leaves the edge: every move, before the paths that return early (a detached popout,
# fullscreen) or don't test it (the power menu open, a button held), by the same edge Caelestia's hover tests; and held
# by a pop-up coming up under a pointer resting there
sidebar_edge_released() { # <Interactions.qml>
    local edge fn
    # (onPositionChanged's in Interactions.qml, move()'s in the four windows' Controller.qml)
    grep -qE '^        root.sidebarHoverOpens\(root.atSidebarEdge\((event\.)?x, (event\.)?y\)\);' <<<"$(grep -A1 '^    onPositionChanged: event => {$\|^    function move(x: real, y: real): void {$' "$1" | tail -1)" ||
        { echo "not the first thing each move does: $(grep -A2 'onPositionChanged: event => {\|function move(x: real, y: real): void {' "$1")"; return; }
    edge=$(sed -n 's/^ *const showSidebarHover = \(.*\);$/\1/p' "$1" | sort -u)
    fn=$(sed -n '/^    function atSidebarEdge(x: real, y: real): bool {$/,/^    }$/p' "$1")
    # (the edge itself, or written out as it)
    [[ $(wc -l <<<"$edge") == 1 ]] && { [[ $edge == "root.atSidebarEdge(x, y)" ]] || grep -qF "return $edge;" <<<"$fn"; } || { echo "its edge isn't the hover's: $fn / $edge"; return; }
    if grep -q sidebarTriggerY <<<"$edge"; then
        grep -qF "$(grep -m1 'const sidebarTriggerY = ' "$1" | sed 's/^ *//')" <<<"$fn" || { echo "its trigger height isn't the hover's: $fn"; return; }
    fi
    grep -q 'root.sidebarHoverOpens(root.atSidebarEdge(root.mouseX, root.mouseY))' <<<"$(grep -A3 'function onHeightChanged() {' "$1")" &&
        grep -q '^        target: root.panels.notifications$' "$1" || echo "not held by a pop-up under a resting pointer"
}
r=$(sidebar_edge_released "$i"); [[ -z $r ]] || fail "the sidebar's hover edge not let go on every path: $r"
# The panels' hover from the screen's very edge reads WindowDrag (a service): imported where it's used (without it every
# hover check failed, a ReferenceError, and the panels opened only by dragging)
for f in "$i" "$dst/modules/drawers/SnapPreview.qml"; do
    ! grep -q 'WindowDrag\.' "$f" || grep -qx 'import qs.services' "$f" || fail "WindowDrag used without importing qs.services: $f"
done
# ...nor the bar's popouts on hover while a window is dragged over the bar (one dragged to the left edge to snap it
# opened the dock's): the bar then as if the pointer were off it, whose path closes an open one
grep -qx '        if (onBar(x, y) && !WindowDrag.dragging && !underLauncher) {' "$i" &&
    grep -qx '        const underLauncher = barBottom && screenState.launcher && onBar(x, y);' "$i" ||
    fail "the bar's popouts open on hover while a window is dragged: $(grep -F 'if (onBar(x, y)' "$i")"
# ...nor over a bottom bar while the launcher is open over it (a popout's shape would run into the launcher's), shut as
# it opens
grep -q 'if (root.screenState.launcher && root.barBottom)' "$i" || fail "a bottom bar's popout left open under the launcher"
grep -q '^            popouts.hasCurrent = false;' <<<"$(grep -A2 -F '        } else if (!underLauncher && (!popouts.currentName.startsWith("traymenu")' "$i")" ||
    fail "the bar's popouts not closed off the bar, or the tray shut moving along a bottom bar under the launcher"
# The panels' edge hover (edgeHover): opens only at the edge, with no button held and no window dragged; an open one
# stays while hovered, a button held over it or not
if command -v node >/dev/null; then
    fn=$(sed -n '/^    function edgeHover(open: bool, atEdge: bool): bool {$/,/^    }$/p' "$i" | sed 's/(open: bool, atEdge: bool): bool {/(open, atEdge) {/')
    [[ -n $fn ]] || fail "edgeHover not patched in"
    seq=$(node -e "let pressed = false; const WindowDrag = { dragging: false };
$fn
const r = [];
r.push(edgeHover(false, true));                              // closed, at the edge: opens
r.push(edgeHover(false, false));                             // closed, off the edge: no
pressed = true; r.push(edgeHover(false, true));              // a button held at the edge: no
r.push(edgeHover(true, false));                              // open, a button held over it: stays
pressed = false; WindowDrag.dragging = true; r.push(edgeHover(false, true)); // a window dragged to the edge: no
console.log(r.join(' '));")
    [[ $seq == "true false false true false" ]] || fail "the panels' edge hover: $seq (want: true false false true false)"
    # ...and on a side with another screen beyond (two side by side): the old band there, the edge elsewhere
    fn=$(sed -n '/^    function sideShared(side: string): bool {$/,/^    }$/p' "$i" | sed 's/(side: string): bool {/(side) {/')
    seq=$(node -e "const a = { x: 0, y: 0, width: 1920, height: 1080 }, b = { x: 1920, y: 0, width: 1152, height: 2048 };
const Quickshell = { screens: [a, b] }; let root = { screen: a };
$fn
const r = [sideShared('right'), sideShared('left'), sideShared('top')];
root = { screen: b }; r.push(sideShared('left'), sideShared('right'));
console.log(r.join(' '));")
    [[ $seq == "true false false true false" ]] || fail "the panels' sides shared with another screen: $seq (want: true false false true false)"
else
    skipped "no node: the panels' edge hover not run"
fi
# The Super menu finds an app by what it is too (its generic name, keywords: "term" found nothing, foot's name is
# Foot), after those found by name, each once; among those, a generic name, then keywords, with a word starting with
# the text first ("term": Foot, a Terminal, before Micro, a Text Editor with the keyword "terminal"; "files": Thunar, a
# File Manager, before Desktop Settings' "dotfiles"; both came second, fzf's order); its prefixes and its search by name
# as Caelestia's after it (query: the list's items whose keys hold the text's letters in order, as Caelestia's fzf
# matches them, in the list's order)
if command -v node >/dev/null; then
    fn=$(sed -n '/^    function search(search: string): var {$/,/^    }$/p' "$dst/modules/launcher/services/Apps.qml" |
        sed 's/(search: string): var {/(search) {/')
    [[ -n $fn ]] || fail "the Super menu's search not found"
    # (what QML's JavaScript lacks taken out of node's: with flatMap the menu came up empty there)
    seq=$(node -e "delete Array.prototype.flatMap; delete Array.prototype.flat; delete Object.fromEntries;
const GlobalConfig = { launcher: { specialPrefix: '>' } };
let keys = ['name'], weights = [1];
const list = [{ entry: 'micro', name: 'Micro', genericName: 'Text Editor', keywords: ['text', 'editor', 'syntax', 'terminal'] },
    { entry: 'desktop-settings', name: 'Desktop Settings', genericName: '', keywords: ['settings', 'dotfiles'] },
    { entry: 'foot', name: 'Foot', genericName: 'Terminal', keywords: ['shell'] },
    { entry: 'termius', name: 'Termius', genericName: 'SSH client', keywords: ['terminal'] },
    { entry: 'thunar', name: 'Thunar', genericName: 'File Manager', keywords: ['file manager', 'explorer', 'folders'] }];
const fuzzy = (t, s) => { let i = 0; for (const c of t) if (c === s[i]) i++; return i === s.length; };
const query = s => list.filter(i => fuzzy(keys.map(k => i[k]).join(' ').toLowerCase(), s.trim().toLowerCase()));
$fn
const r = [search('term'), search('files'), search('foot'), [keys.join('+')], search('>g term')];
console.log(r.map(x => x.join(',')).join(' '));")
    [[ $seq == "termius,foot,micro thunar,desktop-settings foot name micro,foot,termius" ]] ||
        fail "the Super menu's search by what an app is: $seq (want: termius,foot,micro thunar,desktop-settings foot name micro,foot,termius)"
    # (without changing the search's keys: each change rebuilt its whole index, twice a keystroke)
    ! grep -q 'keys = ' <<<"$(sed -n '/then the apps found by what they are/,/return byName.concat(byKind)/p' "$dst/modules/launcher/services/Apps.qml")" ||
        fail "the Super menu's search by what an app is changes the search's keys (its index rebuilt)"
else
    skipped "no node: the Super menu's search not run"
fi
# The sidebar's shortcut mode: added once on a Caelestia without its own (2.5.0)
grep -q 'property bool sidebarShortcutActive' /etc/xdg/quickshell/caelestia/modules/drawers/Interactions.qml ||
    [[ $(grep -c 'property bool sidebarShortcutActive' "$i") == 1 ]] || fail "the sidebar's shortcut mode not patched in"
# Esc (the launcher closing) closes the utilities panel Super+K opened with it, unless hovered: Caelestia's stayed open
launcher_closed=$(sed -n '/^        function onLauncherChanged() {$/,/^        }$/p' "$i")
grep -q 'root.screenState.utilities = false' <<<"$launcher_closed" || fail "the launcher closing leaves the utilities panel open"
# The bar's status icons (shell.json: the sound one on): AgrOS's list replaces Caelestia's own, so it has every icon this
# Caelestia has (a new one not left out of the bar) and none it hasn't
icons=$(sed -n 's/^ *roleValue: "\(.*\)"$/\1/p' /etc/xdg/quickshell/caelestia/modules/bar/components/StatusIcons.qml | LC_ALL=C sort)
ours=$(python3 -c 'import json, sys; print(*sorted(i["id"] for i in json.load(open(sys.argv[1]))["bar"]["statusIcons"]), sep="\n")' \
    "$here/.config/caelestia/shell.json")
[[ -n $icons && $icons == "$ours" ]] || fail "shell.json's status icons aren't Caelestia's: $(paste -sd' ' <<<"$ours") / $(paste -sd' ' <<<"$icons")"
# Its grey card hangs from the top border when it slides down from the top: flush with it, top corners square (rising
# from the bottom, PanelsLeft.qml's: the bottom ones, flush with that)
c=$dst/modules/sidebar/Content.qml
{ grep -q 'topLeftRadius: root.fromBottom ? radius : 0' "$c" && grep -q 'bottomRightRadius: root.fromBottom ? 0 : radius' "$c" &&
    grep -q 'anchors.topMargin: root.fromBottom ? Tokens.padding.large - 2 : 0' "$w" &&
    grep -q 'fromBottom: true' "$dst/modules/drawers/PanelsLeft.qml" && grep -q 'fromTop: true' "$dst/modules/drawers/PanelsLeft.qml"; } ||
    fail "the sidebar's card not flush with the top border: $(grep -n 'Radius\|topMargin' "$c" "$w")"
# ...and its top stays on the border as the opening curve overshoots (an inward notch at its top-left for a moment)
grep -q 'anchors.topMargin: -notifications.anchors.topMargin - Math.max(0, slide)' "$dst/modules/drawers/PanelsRight.qml" ||
    fail "the sidebar's top not held on the border past the end of its opening"
# The Super menu (or any panel) over a fullscreen window shows the whole shell (bar, border), still above the window
# (each of the four windows: drawers/PartWindow.qml); above a fullscreen game only while something of it shows there,
# below
w=$dst/modules/drawers/PartWindow.qml
{ grep -q 'shellHidden: hasFullscreen && !(screenState.launcher || screenState.dashboard' "$w" && grep -q 'fsTransitionProg: shellHidden ? 1' "$w" &&
    grep -q 'mask: shellHidden ? ' "$w"; } ||
    fail "the Super menu over a fullscreen window doesn't show the whole shell: $(grep -n 'shellHidden\|layer:' "$w")"
# The shell in four windows (split_windows, drawers/), with its panels' behaviours: Caelestia's drawers files as
# drawers/ was made from (changed, it's skipped with them all: a WARNING, failed above). Each window drawn only where it is,
# over a fullscreen game only while something of it shows there; the pointer's rules (Controller.qml) Interactions.qml's
d=$dst/modules/drawers
{ grep -q 'PartWindow {' "$d/Drawers.qml" && [[ $(grep -c '^            part: "' "$d/Drawers.qml") == 4 ]] &&
    grep -q 'hasFullscreen ? fsTransitionProg < 1 || showsOverFullscreen' "$d/PartWindow.qml" &&
    grep -q 'function move(x: real, y: real): void' "$d/Controller.qml" && grep -q 'controller.move(controller.mx(event.x), event.y)' "$d/Interactions.qml"; } ||
    fail "the shell isn't in its four windows: $(ls "$d")"
# ...the keyboard to the panel that takes it (panel_keys): only the window holding it takes the keyboard on demand,
# and the focus grab starts on that window alone (Hyprland gave the keyboard to whichever window was under the pointer,
# else any: the power menu's Esc, opened from the bar, went to the bar's window; after Super+K and a click on the
# dashboard, Esc and typing went to the notifications'); Super+N's notifications hold the grab while opened by their
# key; Esc in that window closes every panel
{ [[ $(grep -c '^            wantsKeyboard: scope.keyboardWin === \(left\|right\|top\|bottom\) ' "$d/Drawers.qml") == 4 ]] &&
    grep -q 'windows: scope.keyboardOnly && scope.keyboardWin ? \[scope.keyboardWin\] : \[left, right, top, bottom\]' "$d/Drawers.qml" &&
    grep -q 'if (scope.sidebarByKey)' <<<"$(sed -n '/^        HyprlandFocusGrab {$/,/^        }$/p' "$d/Drawers.qml")" &&
    grep -q 'readonly property bool takesKeyboard: keyboardWin !== null' "$d/Drawers.qml" &&
    grep -q '^            sequence: "Escape"$' "$d/PartWindow.qml" && grep -q '^            enabled: root.wantsKeyboard$' "$d/PartWindow.qml"; } ||
    fail "the panels' keyboard not given to their own window: $(grep -n 'wantsKeyboard\|windows:' "$d/Drawers.qml")"
if command -v node >/dev/null; then
    kw=$(sed -n 's/^ *readonly property PartWindow keyboardWin: \(.*\)$/\1/p' "$d/Drawers.qml")
    esc=$(sed -n '/^        Shortcut {$/,/^        }$/p' "$d/PartWindow.qml" | sed -n '/onActivated: {/,/^            }$/p' | sed '1d;$d')
    seq=$(node -e "const left = 'left', right = 'right', top = 'top', bottom = 'bottom';
const kw = (screenState, barBottom, barTop, sidebarByKey) => $kw;
const r = [];
r.push(kw({ session: true, launcher: false }, true, false, false));   // the power menu: its own window
r.push(kw({ session: false, launcher: true }, true, false, true));    // Super+K over a bottom bar: the launcher's
r.push(kw({ session: false, launcher: true }, false, false, false));  // the launcher with the bar elsewhere
r.push(kw({ session: false, launcher: false }, false, false, true));  // Super+N
r.push(kw({ session: false, launcher: false }, false, true, true));   // Super+N, a top bar: its left column's
r.push(kw({ session: false, launcher: false }, true, false, false));  // nothing (the sidebar hovered)
const root = { screenState: { launcher: true, session: true, sidebar: true, dashboard: true, utilities: true, osd: true } };
(() => {
$esc
})();
r.push(Object.values(root.screenState).some(v => v));
console.log(r.map(String).join(' '));")
    [[ $seq == "right left bottom right top null false" ]] || fail "the panels' keyboard window and Esc: $seq (want: right left bottom right top null false)"
else
    skipped "no node: the panels' keyboard window not run"
fi
# ...a bottom bar's window as tall as the launcher at its fullest from the start (grown as it first opened and as its
# list filled, the bar jolted); the launcher out of a bottom bar, and the dashboard out of a top one, shown from its
# edge, not slid in behind it
{ grep -q 'barBottom ? Math.min(screenH, leftNeeded + step(launcherFull)) : 0' "$d/Drawers.qml" &&
    grep -q 'config.launcher.maxShown' <<<"$(sed -n '/readonly property real launcherFull: {/,/^        }/p' "$d/Drawers.qml")" &&
    grep -q 'clip: root.barEdge === "bottom"' "$d/PanelsEdge.qml" && grep -q 'clip: root.barEdge === "top"' "$d/PanelsEdge.qml"; } ||
    fail "the launcher jolts a bottom bar, or shows over it"
# An external screen's brightness change shows no popup (its slider isn't there: volume alone showed); a built-in one's
# does, once its level was read
w=$dst/modules/osd/Wrapper.qml
b=$(grep -A6 'function onBrightnessChanged' "$w")
grep -q 'eDP|LVDS|DSI' <<<"$b" && grep -q 'root.brightnessRead' <<<"$b" ||
    fail "the brightness popup not kept to built-in screens, or its first read shown: $(grep -A8 'function onBrightnessChanged' "$w")"
# The sidebar's shape needs the utilities panel kept built (sidebar_notifs_only): off with it
grep -q '"sidebar_shape": ("sidebar_notifs_only",)' "$here/.local/share/caelestia-overlay/patch.py" ||
    fail "the sidebar's shape not off with sidebar_notifs_only (its geometry needs it)"
# The bar's window icons with a window Hyprland hasn't given its details yet (no lastIpcObject): no TypeError as it opens
grep -qF 'Icons.getAppCategoryIcon(modelData.lastIpcObject?.class ?? "", "terminal")' "$dst/modules/bar/components/workspaces/Workspace.qml" ||
    fail "the bar's window icons not guarded against a window with no details yet"
# A workspace in the bar shows its minimised windows too (they wait on special:minimised-N), their icons dimmed
grep -qF 't.workspace?.address === `special:minimised-${ws}`' "$dst/services/Hypr.qml" ||
    fail "a workspace's minimised windows not among its windows in the bar"
grep -qF 'modelData.workspace?.address === root.ws ? 1 : 0.5' "$dst/modules/bar/components/workspaces/Workspace.qml" ||
    fail "a minimised window's icon not dimmed in the bar's workspaces"
# Window peek: its pictures in the drawers' window, its service, and the previews that set it (the dock's single
# window and its tiles: that window; the workspace preview: its whole workspace)
{ grep -q 'PeekLayer {' "$dst/modules/drawers/Drawers.qml" && [[ -f $dst/modules/drawers/PeekLayer.qml && -f $dst/services/WindowPeek.qml ]] &&
    [[ $(grep -c 'WindowPeek.enter(' "$dst/modules/bar/popouts/DockMenu.qml") == 2 ]] &&
    grep -q 'peeked = root.workspace;' "$dst/modules/bar/popouts/WorkspacePreview.qml" &&
    grep -q 'WindowPeek.enter(peeked)' "$dst/modules/bar/popouts/WorkspacePreview.qml" &&
    grep -q 'dots.peek_screen(' "$dst/services/WindowPeek.qml" && grep -q 'ws.toplevels.values' "$dst/services/WindowPeek.qml"; } ||
    fail "window peek not patched in"
# ...its pictures over the real desktop (wallpaper and widgets: Hyprland fades out the windows there), no picture of
# the wallpaper over it
! grep -q 'Image {' "$dst/modules/drawers/PeekLayer.qml" || fail "window peek's pictures hide the desktop's widgets"
# ...and a hyprctl that failed (Hyprland not ready at the shell's start) tried again, not taken as done
{ grep -q 'if (code === 0) {' "$dst/services/WindowPeek.qml" && grep -q 'interval: 2000' <<<"$(grep -A3 'id: retry' "$dst/services/WindowPeek.qml")"; } ||
    fail "window peek takes a failed hyprctl as done"
# ...each time later, up to a minute (a config without it for good: not a hyprctl every 2 s all session)
grep -q 'retry.interval = Math.min(retry.interval \* 2, 60000);' "$dst/services/WindowPeek.qml" ||
    fail "window peek retries a failing hyprctl every 2 s for good"
grep -q '^            layer.enabled: true$' <<<"$(sed -n '/^        ScreencopyView {$/,/^        }$/p' "$dst/modules/drawers/PeekLayer.qml")" ||
    fail "window peek's picture of a see-through window shows the windows under the shell"

# Hovering the bar's clock: the month's calendar (the dashboard's) in a popout
{ grep -q 'name: "calendar"' "$dst/modules/bar/popouts/Content.qml" && grep -q 'sourceComponent: ClockCalendar {}' "$dst/modules/bar/popouts/Content.qml" &&
    grep -q '} else if (id === "clock") {' "$dst/modules/bar/Bar.qml" && grep -q 'Dash.Calendar {' "$dst/modules/bar/popouts/ClockCalendar.qml"; } ||
    fail "no calendar on hovering the bar's clock"
# Going down the bar from one entry to the next (the clock's calendar to the status icons under it), its popout isn't
# closed in the gap between them: it stays until the next entry's takes its place
grep -q '^        if (!ch)$' <<<"$(sed -n '/^    function checkPopout(y: real): void {$/,/^    }$/p' "$dst/modules/bar/Bar.qml")" &&
    ! grep -q 'popouts.hasCurrent = false;' <<<"$(grep -A1 '^        if (!ch)' "$dst/modules/bar/Bar.qml")" ||
    fail "the bar's popout closes in the gaps between its entries"
# The top edge opens the dashboard or the notification sidebar, never both at once (a narrow screen's dashboard covers
# the sidebar's span): the dashboard not over the sidebar's span nor with it open, the sidebar not with the dashboard open
w=$i
# (nor over a top utilities panel's span: a bottom bar's, on a narrow screen under the dashboard's ends too)
{ grep -q '(screenState.dashboard || !screenState.sidebar && !withinPanelWidth(panels.sidebar, x, y) && !(utilitiesTop && withinPanelWidth(panels.utilities, x, y)))' "$w" &&
    [[ $(grep -c '&& !screenState.sidebar && !screenState.dashboard)' "$w") == 2 ]]; } ||
    fail "the top edge still opens the dashboard and the sidebar together: $(grep -n 'showDashboard =\|screenState.sidebar)' "$w")"
# The Super menu's settings button, left of the updates one: opens Nexus, the menu closing
w=$dst/modules/launcher/Content.qml
{ grep -q 'id: settingsButton' "$w" && grep -q 'anchors.right: settingsButton.left' "$w" && grep -q 'anchors.right: updatesButton.left' "$w" &&
    grep -q 'WindowFactory.create(null, {});' "$w"; } || fail "no settings button in the Super menu"
# AgrOS's settings pages in Nexus: in its page list and its component list alike (they go by position: as many of
# each), each a page of dots-settings's schema; the files they use import what they use (Variants: Quickshell; a type
# that doesn't resolve stops the whole shell from loading, which qmllint here doesn't catch)
n=$dst/modules/nexus
pages=$(awk '/readonly property list<var> pages/,/^    \]/' "$n/PageRegistry.qml" | grep -cE '^ {8}\{$')
complist=$(awk '/readonly property list<Component> pageComps/,/^    \]/' "$n/PageCompRegistry.qml")
comps=$(grep -cE '^ {8}Component \{$' <<<"$complist")
{ [[ $pages == "$comps" ]] && grep -q 'pageId: "windows"' "$n/PageCompRegistry.qml" && grep -q 'label: "Windows", // caelestia-overlay' "$n/PageRegistry.qml" &&
    [[ -f $dst/services/AgrosSettings.qml && -f $n/common/AgrosRow.qml && -f $n/pages/AgrosPage.qml ]]; } ||
    fail "AgrOS's pages not in Nexus, or its lists out of step ($pages pages, $comps components)"
# Nexus opens on AgrOS's Home; Display where Nexus's TODO was, Updates in its placeholder, Shortcuts; the bar's popout
# still opens its pages (Wallpaper & style...) where they went; the shortcut recorder over Nexus, and the shell's restart
# a change needs held until Nexus closes; dots-settings's other pages folded into Nexus's own, without what Nexus sets
{ grep -q 'AgrosHome {}' <<<"$complist" &&
    [[ $(grep -m1 -oE 'label: [^,]+' < <(awk '/readonly property list<var> pages/,/^    \]/' "$n/PageRegistry.qml")) == 'label: "Home"' ]] &&
    grep -q 'AgrosDisplay {}' "$n/PageCompRegistry.qml" && grep -q 'AgrosUpdates {}' "$n/PageCompRegistry.qml" && grep -q 'AgrosTools {}' "$n/PageCompRegistry.qml" && grep -q 'AgrosManual {}' "$n/PageCompRegistry.qml" &&
    grep -q 'pageId: "keys"' "$n/PageCompRegistry.qml" &&
    grep -qF 'PageRegistry.pages.findIndex(p => p.icon === ({ appearance: "palette", network: "wifi", bluetooth: "devices_other", audio: "volume_up" })[root.queuedMode])' "$dst/modules/bar/popouts/Wrapper.qml" &&
    grep -q 'AgrosKeyCapture {' "$n/Nexus.qml" && grep -q 'Component.onDestruction: AgrosSettings.flush()' "$n/Nexus.qml" &&
    grep -q '^import qs.modules.nexus.common$' "$n/Nexus.qml"; } || fail "Nexus's AgrOS pages (Home, Display, Updates, Shortcuts) not where they go"
for page in WallpaperAndStyle PanelsPage ServicesPage; do
    grep -q 'AgrosSections {' "$n/pages/$page.qml" || fail "dots-settings's leftovers not folded into Nexus's $page"
done
# ...and the desktop's default apps on Apps, after Caelestia's own (what the shell opens), before its Library
grep -q 'pageIds: \["defaults"\]' <<<"$(grep -A5 'AgrosSections {' "$n/pages/AppsPage.qml")" &&
    (($(grep -n 'pageIds: \["defaults"\]' "$n/pages/AppsPage.qml" | cut -d: -f1) < $(grep -n 'app library' "$n/pages/AppsPage.qml" | cut -d: -f1))) ||
    fail "the default apps not on Nexus's Apps page"
grep -qE 'readonly property var covered: \[.*"bar\.persistent".*\]' "$n/common/AgrosSections.qml" ||
    fail "Caelestia's options Nexus sets itself not listed (they'd show twice): $(grep 'property var covered' "$n/common/AgrosSections.qml")"
# The pages in AgrOS's groups (Home; Look & feel; Devices; Apps & shortcuts; System), the components moved with them
# (each page's component still the one after it was), a title over each group, the search keeping what it finds
icons=$(awk '/readonly property list<var> pages/,/^    \]/' "$n/PageRegistry.qml" | grep -oE '^ {12}icon: "[a-z_]+"' | sed -E 's/.*"(.*)"/\1/' | tr '\n' ' ')
[[ $icons == "home palette select_window dock_to_bottom monitor volume_up mouse devices_other wifi apps rocket_launch keyboard update bedtime handyman auto_awesome build globe group tune menu_book info " ]] ||
    fail "Nexus's pages not in AgrOS's groups: $icons"
want='AgrosHome{} WallpaperAndStyle{} pageId:"windows" PanelsPage{} AgrosDisplay{} pageId:"caelestia" '
[[ $(grep -E 'AgrosHome \{\}|WallpaperAndStyle \{\}|pageId: "windows"|PanelsPage \{\}|AgrosDisplay \{\}|pageId: "caelestia"' <<<"$complist" | tr -d ' ' | tr '\n' ' ') == "$want" ]] ||
    fail "Nexus's page components not moved with their pages"
{ grep -qF 'readonly property var titles: {"look": "Look & feel", "devices": "Devices", "apps": "Apps & shortcuts", "system": "System"}' "$n/PageRegistry.qml" &&
    grep -q 'text: item.groupTitle' "$n/navpane/NavLocations.qml" && grep -q 'AgrosSettings.matches(p, nState.searchText)' "$n/navpane/NavLocations.qml" && grep -qF 'j > index && root.shown[j]' "$n/navpane/NavLocations.qml" &&
    grep -q 'property: "searchText"' "$n/NavPane.qml"; } || fail "the nav list's group titles or search missing"
# Quicker page changes (no slow fades left), pages as wide as the window less a margin
! grep -q 'Anim.SlowEffects' "$n/Pages.qml" "$n/common/StackPage.qml" && grep -q 'Math.round(width \* 0.92)' "$n/common/PageBase.qml" ||
    fail "Nexus's page changes not quicker, or its pages not wider"
grep -q '360); // caelestia-overlay: no taller than 360' "$n/pages/WallpaperAndStyle.qml" && grep -q 'AgrosSections {' "$n/pages/WallpaperAndStyle.qml" &&
    grep -q 'Math.floor(width / 260)' "$n/pages/wallandstyle/WallpaperSelect.qml" || fail "the wallpaper's preview or the wallpapers' rows not sized to the window"
# Each screen's own wallpaper with the wallpapers (not on Display); a page's skeleton drawn while it's made, the page a
# frame later; the long lists' button the menus' split button
{ grep -q "AgrosScreenWalls {" "$n/pages/wallandstyle/WallpaperSelect.qml" && grep -q "visible: !screenWalls.visible" "$n/pages/WallpaperAndStyle.qml" && [ -f "$n/common/AgrosScreenWalls.qml" ] &&
    ! grep -q 'onlyGroups: \["Wallpaper"\]' "$n/pages/AgrosDisplay.qml" &&
    grep -q 'AgrosSkeleton {' "$n/Pages.qml" && grep -q 'onTriggered: root.buildPage(root.pendingIdx)' "$n/Pages.qml" && grep -q 'if (idx === pendingIdx)' "$n/Pages.qml" && grep -q 'if (idx !== pendingIdx)' "$n/Pages.qml" &&
    grep -q 'stateLayer.onClicked: root.listOpen = !root.listOpen' "$n/common/AgrosRow.qml"; } ||
    fail "screens' wallpapers not with the wallpapers, no page skeleton, or the lists' button not the split one"
# AgrOS's pages (on Nexus's PageBase, whose one child is its content, an Item): a Timer or a Process there failed to
# load, and with it the whole shell (no bar, no wallpaper); lint passed it
for f in "$n"/common/Agros*.qml "$n"/pages/Agros*.qml; do
    grep -q '^PageBase {$' "$f" || continue
    kids=$(grep -E '^    [A-Z][A-Za-z.]* \{$' "$f" | tr -d ' {' | tr '\n' ' ')
    [[ $kids =~ ^[A-Za-z.]+\ $ && ! $kids =~ ^(Timer|Process|Connections|QtObject|FileView|Binding|Variants)\  ]] ||
        fail "${f##*/}: a page's one child must be an Item (its content), not: $kids"
done
# The search: AgrOS's settings it finds in the page's place (cleared when one's page is opened); AgrOS's settings read
# again every few seconds while Nexus is open (one changed elsewhere shows)
{ grep -q 'AgrosSearch {' "$n/Nexus.qml" && grep -q 'visible: !agrosSearch.visible' "$n/Nexus.qml" &&
    grep -q 'onTriggered: AgrosSettings.refresh()' "$n/Nexus.qml" && grep -q 'signal clearSearch' "$n/NexusState.qml" &&
    grep -q 'searchField.text = "";' "$n/NavPane.qml" && [[ -f $n/common/AgrosSearch.qml ]]; } ||
    fail "the search doesn't list the settings it finds, or settings changed elsewhere don't show"
# The wallpaper in Caelestia's frame, pushed in by the bar as it grows when the shell starts (its window the whole
# screen: kept clear of the frame's zones, a black band showed where the bar would be until it was there)
bgq=$dst/modules/background/Background.qml
{ grep -q 'readonly property real edge: bar?.width ?? 0' "$bgq" && grep -q 'anchors.leftMargin: bar?.exclusiveZone ?? 0' "$bgq" &&
    ! grep -q 'exclusionMode: ExclusionMode.Normal' "$bgq" &&
    # (the desktop widgets line up with it by these words in the file: .config/quickshell/widgets)
    grep -q 'ExclusionMode.Normal' "$bgq"; } || fail "the wallpaper not in the frame, or not pushed in by the bar as the shell starts"
# Settings opened at a page (nexus openPage update: the Updates launcher), and at Updates from a check's notification
{ grep -qR 'function openPage(icon: string): void' "$dst/modules/Shortcuts.qml" "$dst/daemons/Shortcuts.qml" 2>/dev/null &&
    grep -q 'p.icon === AgrosSettings.openAt' "$n/Nexus.qml" && grep -q 'listFile = AgrosSettings.updatesList;' "$n/pages/AgrosUpdates.qml"; } ||
    fail "Settings can't be opened at a page (Updates from its notifications)"
# Back and forward (buttons by the title, the mouse's), no close button in Nexus's own window
{ grep -q 'function back(): void' "$n/NexusState.qml" && grep -q 'remember(); // caelestia-overlay' "$n/NexusState.qml" &&
    grep -q 'acceptedButtons: Qt.BackButton | Qt.ForwardButton' "$n/Nexus.qml" && grep -q 'visible: !root.nState.isWindow' "$n/Nexus.qml" && grep -q 'implicitWidth: root.nState.isWindow ? 0 :' "$n/Nexus.qml" &&
    grep -q 'icon: "arrow_forward"' "$n/common/PageBase.qml"; } || fail "Nexus's back and forward missing, or its close button still in its window"
# (Wallpaper & style's Colours: AgrOS's colour settings, while Caelestia's is a placeholder)
grep -q 'Page under construction' /etc/xdg/quickshell/caelestia/modules/nexus/pages/wallandstyle/ColourSelect.qml &&
    ! grep -q 'onlyGroups: \["Colors"\]' "$n/pages/wallandstyle/ColourSelect.qml" && fail "Colors still a page under construction"
for f in "$n"/common/Agros*.qml "$n"/pages/Agros*.qml "$dst/services/AgrosSettings.qml"; do
    for ty in Variants ScriptModel Process StdioCollector Singleton FileView; do
        ! grep -qE "^\s*$ty \{|: $ty \{" "$f" || grep -qE '^import Quickshell(\.Io)?$' "$f" || fail "$f uses $ty without importing Quickshell"
    done
done
# What the patched files add to qmllint's findings on Caelestia's own (each file against the same one unpatched, both
# with Quickshell's qs.* modules laid out as it does): no member or type the patches use that isn't there (a rename
# upstream that would only show as an error at run time, a feature quietly not working), no property shadowing
# Caelestia's
cat >"$t/lint.py" <<'P'
import hashlib, json, os, re, subprocess, sys
src, dst, work = sys.argv[1:]
kinds = ("missing-property", "missing-type", "unresolved-type", "property-override", "redundant-optional-chaining")
def tree(root, out):
    # qs.<dir> modules as Quickshell makes them: a qmldir per folder, its files (copies, so each file's folder is its own)
    for d, _, files in os.walk(root, followlinks=True):
        rel = os.path.relpath(d, root)
        mod = "qs" if rel == "." else "qs." + rel.replace(os.sep, ".")
        od = os.path.join(out, *mod.split("."))
        os.makedirs(od, exist_ok=True)
        lines = [f"module {mod}"]
        for f in sorted(files):
            if not f.endswith((".qml", ".js")):
                continue
            text = open(os.path.join(d, f), encoding="utf-8").read()
            open(os.path.join(od, f), "w", encoding="utf-8").write(text)
            if f.endswith(".qml") and f[0].isupper():
                lines.append(("singleton " if "pragma Singleton" in text else "") + f"{f[:-4]} 1.0 {f}")
        open(os.path.join(od, "qmldir"), "w").write("\n".join(lines) + "\n")
def lint(root, rels):
    """Each file's findings, {rel: set}: one qmllint for all of them (one a file was ~1,000 runs a test, the suite's
    slowest part), its warnings told apart by the path each starts with"""
    paths = {os.path.join(root, "qs", r): r for r in rels if os.path.exists(os.path.join(root, "qs", r))}
    found = {r: set() for r in rels}
    if not paths:
        return found
    out = subprocess.run(["/usr/lib/qt6/bin/qmllint", "-I", root, *paths], stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, text=True).stdout
    for l in out.splitlines():
        if not (l.startswith("Warning: ") and l.endswith(tuple(f"[{k}]" for k in kinds))):
            continue
        # (the finding without its place: a line number moved by a patch isn't a new one)
        m = re.match(r"^(\S+?):\d+:\d+: (.*)$", l.split(": ", 1)[1])
        if m and m[1] in paths:
            found[paths[m[1]]].add(m[2])
    return found
# Caelestia's side the same for every patched copy linted against it (the test's four builds): its tree and findings
# kept in the test's folder, by its path, each file linted once
def base_lint(rels):
    cache = os.path.join(os.path.dirname(work), "lint-base-" + hashlib.sha1(os.path.realpath(src).encode()).hexdigest()[:12])
    if not os.path.isdir(f"{cache}/tree"):
        tree(src, f"{cache}/tree")
    try:
        known = {r: set(v) for r, v in json.load(open(f"{cache}/found.json")).items()}
    except (OSError, ValueError):
        known = {}
    todo = [r for r in rels if r not in known]
    if todo:
        known |= lint(f"{cache}/tree", todo)
        json.dump({r: sorted(v) for r, v in known.items()}, open(f"{cache}/found.json", "w"))
    return known
# The types a module passes on from another (its qmldir's "import <module>"): Qt 6.12.1's qmllint no longer follows
# those, so one a file does import that way (Quickshell.Hyprland's HyprlandWorkspace, from Quickshell.Hyprland._Ipc)
# came out unresolved; a misspelt type, or one whose module the file doesn't import, still does. The module's own too:
# one its submodule's type uses (Quickshell's margins, PanelWindow's in Quickshell._Window) came out unresolved as well
qml = "/usr/lib/qt6/qml"
def passed_on(module):
    try:
        lines = open(os.path.join(qml, *module.split("."), "qmldir"), encoding="utf-8").read().splitlines()
    except OSError:
        return set()
    names = set()
    for sub in [module] + [l.split()[1] for l in lines if l.startswith("import ") and len(l.split()) > 1]:
        d = os.path.join(qml, *sub.split("."))
        for f in (os.listdir(d) if os.path.isdir(d) else []):
            if f.endswith(".qmltypes"):
                names |= set(re.findall(r'"%s/(\w+) [\d.]+"' % re.escape(sub), open(os.path.join(d, f), encoding="utf-8").read()))
    return names
# (the type: named in an unresolved one; a missing one's, its property's as the file declares it)
def blind(path, w):
    text = open(path, encoding="utf-8").read()
    ty = re.search(r'^Type (\w+) is used|"(\w+)"', w) if w.endswith("[unresolved-type]") else None
    prop = re.search(r'^No type found for property "(\w+)"', w) if w.endswith("[missing-type]") else None
    name = ty and (ty[1] or ty[2]) or prop and (re.search(r"\bproperty ([\w.]+) %s\b" % prop[1], text) or [None, None])[1]
    mods = re.findall(r"^import ([\w.]+)\s*$", text, re.M)
    return bool(name) and any(name in passed_on(m) for m in mods)
if src == "--blind":  # (--blind <file> <finding>: the check alone, for the self-check below)
    sys.exit(0 if blind(dst, work) else 1)
# A file nothing else in the shell makes never loads, so it can't fail: the split shell leaves Caelestia's
# ContentWindow.qml unmade (its Interactions now AgrOS's, so it wouldn't load). A cast to it doesn't make one: Menu.qml's
# "win as ContentWindow" is null, as for any other window, even for a type that doesn't load (Qt 6.12's qml tool)
# (named outside a comment, and not only in a cast: PartBg.qml's comment says it's from ContentWindow.qml)
texts = {os.path.join(d, f): re.sub(r"(?m)^\s*//.*|\s//.*", "", open(os.path.join(d, f), encoding="utf-8").read())
         for d, _, files in os.walk(dst) for f in files if f.endswith(".qml")}
def used(path):
    name = os.path.basename(path)[:-4]
    return not name[0].isupper() or any(re.search(r"(?<!\bas )\b%s\b" % name, t) for p, t in texts.items() if p != path)
# A file the overlay makes from one of Caelestia's, judged against that one too: the split shell's PartWindow.qml is its
# ContentWindow.qml (main's game mode rounding there as in Caelestia's own, linted against the installed types)
made_from = {"modules/drawers/PartWindow.qml": "modules/drawers/ContentWindow.qml"}
tree(dst, f"{work}/dst")
mine = {}
for d, _, files in os.walk(dst):
    for f in files:
        full = os.path.join(d, f)
        if f.endswith(".qml") and not os.path.islink(full) and used(full):
            mine[os.path.relpath(full, dst)] = full
base = base_lint(sorted(set(mine) | {made_from[r] for r in mine if r in made_from}))
new = lint(f"{work}/dst", sorted(mine))
for rel in sorted(mine):
    for w in sorted(new[rel] - base[rel] - (base[made_from[rel]] if rel in made_from else set())):
        if not blind(mine[rel], w):
            print(f"{rel}: {w}")
P
# lint_new <Caelestia> <patched copy>: those findings, one a line (none: qmllint not installed)
lint_new() { [[ ! -x /usr/lib/qt6/bin/qmllint ]] || python3 -I "$t/lint.py" "$1" "$2" "$(mktemp -d -p "$t")"; }
# A menu kept inside its window, and left where it is before it has one (no parent yet: reading its size warned)
[[ $(grep -c 'return root.parent ? Math.max(0, Math.min(at, root.parent.\(width - width\|height - height\))) : at;' \
    "$dst/components/controls/Menu.qml") == 2 ]] || fail "menus not kept inside their window, or clamped with no window yet"
new=$(lint_new /etc/xdg/quickshell/caelestia "$dst")
[[ -z $new ]] || fail "the patched QML uses what Caelestia doesn't have (qmllint): $new"
# ...and every type the built shell makes is one this Qt, Quickshell, Caelestia or the overlay has: qmllint can't
# resolve Caelestia's own imports (qs.components...), so a component Caelestia removed passed it unseen (2.6.0 took
# StyledClippingRect away; Settings' AgrosRow still made one and the whole shell failed to load after the update)
gone=$(python3 -I - "$dst" <<'P'
import glob, os, re, sys
dst = sys.argv[1]
known = set()
for f in glob.glob("/usr/lib/qt6/qml/**/*.qmltypes", recursive=True):
    for e in re.findall(r'exports:\s*\[([^\]]*)\]', open(f, encoding="utf-8", errors="replace").read()):
        known |= {m.split("/")[-1].split(" ")[0] for m in re.findall(r'"([^"]+)"', e)}
for f in glob.glob("/usr/lib/qt6/qml/**/qmldir", recursive=True):
    for line in open(f, encoding="utf-8", errors="replace"):
        p = line.split()
        if len(p) >= 3 and p[-1].endswith(".qml"):
            known.add(p[1] if p[0] in ("singleton", "internal") else p[0])
qml = glob.glob(dst + "/**/*.qml", recursive=True)
known |= {os.path.basename(f)[:-4] for f in qml}
bad = set()
for f in qml:
    text = open(f, encoding="utf-8", errors="replace").read()
    inline = set(re.findall(r"^\s*component\s+(\w+)\s*:", text, re.M))
    for m in re.finditer(r"^\s*([A-Z]\w*)\s*\{", text, re.M):
        if m.group(1) not in known | inline:
            bad.add(f"{os.path.relpath(f, dst)}: {m.group(1)}")
print(" ".join(sorted(bad)))
P
)
[[ -z $gone ]] || fail "the built shell makes types nothing has (one Caelestia removed?): $gone"
# (on any Qt: a Hyprland type imported as Quickshell passes it on not reported, a misspelt one and one used without
# its import still are)
mkdir -p "$t/lp/src" "$t/lp/dst"
printf '%s\n' 'import QtQuick' 'import Quickshell.Hyprland' 'QtObject {' '    property HyprlandWorkspace a' \
    '    function f(m: HyprlandMonitor): void {}' '    function g(w: HyprlandWorkspce): void {}' '}' >"$t/lp/dst/Probe.qml"
printf '%s\n' 'import QtQuick' 'QtObject {' '    function h(c: HyprlandToplevel): void {}' '}' >"$t/lp/dst/NoImport.qml"
# (both made by the shell; a file nothing makes, only cast to, never loaded: not reported)
printf '%s\n' 'import QtQuick' 'Item {' '    Probe {}' '    NoImport {}' '    function k(o: QtObject): bool { return (o as Unused) !== null; }' \
    '}' >"$t/lp/dst/shell.qml"
printf '%s\n' 'import QtQuick' 'QtObject {' '    function u(c: HyprlandWorkspce): void {}' '}' >"$t/lp/dst/Unused.qml"
probe=$(lint_new "$t/lp/src" "$t/lp/dst")
[[ ! -x /usr/lib/qt6/bin/qmllint ]] || { [[ $probe == *'"HyprlandWorkspce"'* && $probe == *'"HyprlandToplevel"'* &&
    $probe != *'"HyprlandWorkspace"'* && $probe != *'"HyprlandMonitor"'* && $probe != *Unused.qml* ]] ||
    fail "the qmllint check misjudges Quickshell's passed-on types: $probe"; }
# (Qt 6.12.1's other two forms of it, whatever this Qt's qmllint says: a property of a passed-on type, and Quickshell's
# own margins on its PanelWindow, not reported; a property of a type no import has, and margins without Quickshell, are)
printf '%s\n' 'import QtQuick' 'import Quickshell' 'import Quickshell.Hyprland' 'PanelWindow {' \
    '    required property HyprlandMonitor monitor' '    property Foo foo' '    margins.left: 1' '}' >"$t/lp/Win.qml"
blind() { python3 -I "$t/lint.py" --blind "$t/lp/$1" "$2"; }
missing='This may be due to a missing import statement or incomplete qmltypes files. [missing-type]'
[[ ! -d /usr/lib/qt6/qml/Quickshell/Hyprland ]] || {
    blind Win.qml "No type found for property \"monitor\". $missing" && ! blind Win.qml "No type found for property \"foo\". $missing" &&
    blind Win.qml 'Type margins is used but it is not resolved [unresolved-type]' &&
    ! blind dst/NoImport.qml 'Type margins is used but it is not resolved [unresolved-type]'; } ||
    fail "the qmllint check misjudges Qt 6.12.1's missing types and Quickshell's margins"

# The colours in the shell's first frame: AMOLED's setting and the scheme read as Colours is made (blocking), not as
# they load (Caelestia's default dark showed for a moment at every start)
# (Caelestia after 2.6.0: its colours in C++, read before any QML; AgrosAmoled reads the setting, blocking, from DotsSettings)
if [[ -f /etc/xdg/quickshell/caelestia/services/Colours.qml ]]; then
c=$dst/services/Colours.qml
on_start=$(sed -n '/^    Component.onCompleted: {$/,/^    }$/p' "$c")
# (the setting from DotsSettings, the shell's one read of settings.json: read as it's made, blocking, before this)
ds=$dst/services/DotsSettings.qml
{ grep -q '^        blockLoading: true' "$c" && grep -q 'readonly property bool amoled: DotsSettings.values\["look.amoled"\] !== false' "$c" &&
    grep -q '^        blockLoading: true' "$ds" && grep -q '^    Component.onCompleted: parse(file.text())$' "$ds" &&
    grep -q 'root.load(scheme, false);' <<<"$on_start" && grep -q 'const scheme = schemeFile.text();' <<<"$on_start"; } ||
    fail "the shell's first frame not in the scheme's colours: $on_start"
else
    grep -q '^        blockLoading: true' "$dst/services/DotsSettings.qml" && grep -q 'DotsSettings.values\["look.amoled"\]' "$dst/services/AgrosAmoled.qml" ||
        fail "AMOLED's setting not read before the shell's first frame (AgrosAmoled, DotsSettings)"
fi
# What kept an open panel redrawing: a text field's cursor blinks for 10 s after the last key or focus, then stays
# (an open Super menu redrew its window for as long as it was open); the dashboard's gauges jump small changes (each
# reading glided into the next, an open dashboard never still)
f=$dst/components/controls/TextFieldBase.qml
# (Caelestia after 2.6.0: the cursor a part of its own, TextCursor)
[[ ! -f /etc/xdg/quickshell/caelestia/components/controls/TextCursor.qml ]] || f=$dst/components/controls/TextCursor.qml
{ grep -q '&& !\(cursor\|root\).disableBlink && blinking.running$' "$f" && grep -q '^ *interval: 10000$' "$f" &&
    [[ $(grep -c 'blinking.restart();' "$f") == 2 ]]; } || fail "the text cursor blinks on for good: $(grep -n 'blink' "$f")"
for f in dash/Resources.qml performance/HeroCard.qml performance/MemoryCard.qml performance/StorageCard.qml; do
    grep -q 'targetProperty.object as CircularProgress).clampedVal) < 0.05 ? 0 :' "$dst/modules/dashboard/$f" || fail "the gauges of $f glide every change"
done
# ...and what redrew a window with nothing in it changing: a bottom bar's utilities panel, shut in the left border's
# column, set at once to the width Caelestia's ends up at while the notification sidebar slides on the screen's other
# side (Caelestia's width, beside the sidebar, follows its slide: the whole column redrawn every frame of it); settled,
# Caelestia's width; open, Caelestia's
f=$dst/modules/drawers/PanelsLeft.qml
width=$(sed -n 's/^                implicitWidth: \(offsetScale < 1 ? .*\)$/\1/p' "$f")
# (Caelestia's: one line up to 2.5.0; from 2.6.0 a block, run here as a function)
caelestia=$(sed -n 's/^    implicitWidth: \(.*sidebarLerp.*\)$/\1/p' "$dst/modules/utilities/Wrapper.qml")
[[ -n $caelestia ]] || caelestia=$(sed -n '/^    implicitWidth: {$/,/^    }$/p' "$dst/modules/utilities/Wrapper.qml" |
    sed '1s/.*/(() => {/; $s/.*/})()/' | tr '\n' ' ')
[[ $caelestia == *sidebarLerp* ]] || caelestia=
{ [[ -n $width && -n $caelestia ]] && grep -qx 'import Caelestia.Config' "$f"; } || fail "the column's shut utilities panel follows the sidebar's slide: $(grep -n 'implicitWidth' "$f")"
if ! command -v node >/dev/null; then
    skipped "no node: the column's utilities panel's width not run"
elif [[ -n $width && -n $caelestia ]]; then
    # each: the sidebar's state, it active, its offsetScale, the panel's sidebarLerp and offsetScale; settled or not.
    # (The sidebar's state on but it not active: up to 2.5.0 the panel's beside it all the same (lerp 1, width 0); from
    # 2.6.0 only while it's active (lerp 0, Caelestia's width))
    if [[ $width == *"screenState.sidebar ?"* ]]; then on_lerp=1 want="400 448 448 400 0 312"; else on_lerp=0 want="400 448 448 400 400 312"; fi
    widths=$(node -e "const Tokens = { sizes: { utilities: { width: 400 } } }, screenState = {}, sidebar = { width: 448 };
let horizontalStretch = 1, sidebarLerp, offsetScale, utilLerp = 1;
const r = [];
for (const [on, active, o, l, u, settled] of [[false, false, 1, 0, 1, true], [true, true, 0.5, 0.5, 1, false], [true, true, 0, 1, 1, true],
        [false, false, 0.5, 0.5, 1, false], [true, false, 1, $on_lerp, 1, true], [true, true, 0.5, 0.5, 0.5, false]]) {
    screenState.sidebar = on; sidebar.shouldBeActive = active; sidebar.offsetScale = o; sidebarLerp = l; offsetScale = u;
    const ours = $width, theirs = $caelestia;
    r.push(ours + (settled && ours !== theirs ? '(Caelestia: ' + theirs + ')' : ''));
}
console.log(r.join(' '));")
    [[ $widths == "$want" ]] || fail "the column's utilities panel's width: $widths (want: $want)"
fi
# The dock's launch spinner (markLaunched): each launch's screen is the one focused as the dock first saw it, and its
# spinner ends once a new game window opens (or one of its app), not on a window that was there before; run as QML's
# JavaScript has it (no Object.fromEntries there: it threw on every look, and no spinner ever ended)
f=$dst/modules/bar/components/Dock.qml
fn=$(sed -n '/^    function markLaunched(): void {$/,/^    }$/p' "$f" | sed 's/(): void {/() {/')
[[ -n $fn ]] || fail "the dock's launch spinner has no markLaunched"
if command -v node >/dev/null && [[ -n $fn ]]; then
    seq=$(node -e "delete Array.prototype.flatMap; delete Array.prototype.flat; delete Object.fromEntries;
let launchBefore = {}, launchScreen = {}, launchDone = {};
const Hypr = { focusedMonitor: { name: 'DP-2' }, toplevels: { values: [{ address: 'a', lastIpcObject: { class: 'old', tags: ['game*'] } }] } };
const keyFor = id => id === 'steam_app_9' ? 'net.lutris.ow-1' : id, windowId = ipc => ipc?.class ?? '';
let launching = [{ id: 'net.lutris.ow-1', line: 'net.lutris.ow-1 100' }, { id: 'net.lutris.b-2', line: 'net.lutris.b-2 100' }];
$fn
const r = [];
markLaunched(); r.push(launchScreen['net.lutris.ow-1 100'], Object.keys(launchDone).length);
Hypr.focusedMonitor = { name: 'HDMI-A-1' }; markLaunched(); r.push(launchScreen['net.lutris.ow-1 100']);
Hypr.toplevels.values.push({ address: 'b', lastIpcObject: { class: 'steam_app_9', tags: [] } });
markLaunched(); r.push(!!launchDone['net.lutris.ow-1 100'], !!launchDone['net.lutris.b-2 100']);
Hypr.toplevels.values.push({ address: 'c', lastIpcObject: { class: 'x.exe', tags: ['game*', 'hdr'] } });
markLaunched(); r.push(!!launchDone['net.lutris.b-2 100']);
console.log(r.join(' '));" 2>&1)
    [[ $seq == "DP-2 0 DP-2 true false true" ]] || fail "the dock's launch spinner: $seq (want: DP-2 0 DP-2 true false true)"
elif [[ -n $fn ]]; then
    skipped "no node: the dock's launch spinner not run"
fi
# ...and nothing of the overlay's calls what QML's JavaScript lacks (Object.fromEntries, Array's flat and flatMap)
bad=$(grep -n -E 'Object\.fromEntries\(|\.flatMap\(|\.flat\(' "$here"/.local/share/caelestia-overlay/*.qml "$here"/.local/share/caelestia-overlay/drawers/*.qml "$here"/.config/quickshell/*/*.qml 2>/dev/null || true)
[[ -z $bad ]] || fail "the overlay calls what QML's JavaScript hasn't: $bad"
# ...nor binds a CircularIndicator's running: Caelestia's sets it itself as it's made, which drops the binding (the dock's
# spinner, on a cell made while its game started, never stopped); a Binding element sets it
bad=$(python3 -c '
import re, sys
for p in sys.argv[1:]:
    s = open(p).read()
    for m in re.finditer(r"^( *)CircularIndicator \{\n(.*?)^\1\}", s, re.M | re.S):
        if re.search(r"^ *running:", m.group(2), re.M):
            print(p, end=" ")' "$here"/.local/share/caelestia-overlay/*.qml "$here"/.local/share/caelestia-overlay/drawers/*.qml)
[[ -z $bad ]] || fail "a CircularIndicator's running bound (dropped as it's made): $bad"
grep -q 'property: "running"' "$dst/modules/bar/components/Dock.qml" || fail "the dock's spinner isn't run by a Binding"
# A temperature with no sensor (a VM: Caelestia's services give 0) shows "—", not 0°C: the dashboard's CPU and GPU cards,
# the lock screen's CPU
for f in "$dst/modules/dashboard/performance/HeroCard.qml" "$dst/modules/lock/Resources.qml"; do
    e=$(sed -n 's/^ *text: \(.*Units\.formatSensorTemp(.*\)$/\1/p' "$f" | sed 's| // caelestia-overlay.*||')
    [[ -n $e ]] || { fail "no temperature text in $f"; continue; }
    command -v node >/dev/null || { skipped "no node: $f's temperature not run"; continue; }
    seq=$(node -e "const Units = { formatSensorTemp: t => t + '°C' }; const r = [];
for (const t of [0, 47]) { const root = { temperature: t }, Cpu = { temperature: t }; r.push($e); }
console.log(r.join(' '));")
    [[ $seq == "— 47°C" ]] || fail "a temperature with no sensor in $f: $seq (want: — 47°C)"
done
# The network popout has Open settings, Wi-Fi's and Ethernet's alike (one button, shown in both views), as the sound and
# Bluetooth ones: Settings at the Network page
f=$dst/modules/bar/popouts/Network.qml
b=$(sed -n '/^    IconTextButton {$/,/^    }$/p' "$f")
{ ! grep -q 'visible:' <<<"$b" && grep -q 'text: Tr.tr("Open settings")' <<<"$b" &&
    grep -q 'onClicked: root.popouts.detachRequested("network")' <<<"$b" &&
    grep -qF 'network: "wifi"' "$dst/modules/bar/popouts/Wrapper.qml" && grep -q 'icon: "wifi",' "$dst/modules/nexus/PageRegistry.qml"; } ||
    fail "the network popout has no Open settings for Settings' Network page, in both views"
# One forecast for the dashboard and the desktop weather widget (weather_shared): each fetched its own at its own times
# and they disagreed. Caelestia's fetches every half hour (each minute while it has none) and writes it where the widget
# reads it; the widget shows it when it's fresh and for the same setting, else fetches its own
f=$dst/services/Weather.qml wq=$here/.config/quickshell/widgets/shell.qml
# shellcheck disable=SC2016  # (QML's own ${...}, matched as written)
{ grep -q 'sharedFile.setText(JSON.stringify({ setting: GlobalConfig.services.weatherLocation, city: root.city, fetched: Date.now(), data: json }));' <<<"$(grep -A3 'hourlyForecast = hourlyList;' "$f")" &&
    grep -q '^        path: `${Paths.cache}/agros-weather.json`$' "$f" && grep -q 'interval: 1800000 ' "$f" &&
    grep -q 'running: !root.cc' "$f" &&
    grep -qF 'cache: `${Quickshell.env("XDG_CACHE_HOME") || `${home}/.cache`}/caelestia`' "$dst/utils/Paths.qml" &&
    grep -qF 'path: `${Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache"}/caelestia/agros-weather.json`' "$wq" &&
    grep -q 'if (useShared())' <<<"$(grep -A1 '^    function fetchWeather(): void {$' "$wq")"; } ||
    fail "the dashboard's forecast not the desktop widget's"
# ...and a place Open-Meteo can't find (misspelt) asked for once, then again by that retry each minute
# (weather_geocode_retry): Caelestia's asked again at once, in a loop, for as long as the shell ran; its forecast emptied
if command -v node >/dev/null; then
    fn=$(sed -n '/^    function fetchCoordsFromCity(cityName: string): void {$/,/^    }$/p' "$f" | sed 's/(cityName: string): void {/(cityName) {/')
    [[ -n $fn ]] || fail "Caelestia's weather has no fetchCoordsFromCity"
    seq=$(node -e "const Tr = { locale: { name: 'en_US' } }; let n = 0, loc = '1,2', city = '', cc = { tempC: 20 }, forecast = [1], hourlyForecast = [1];
const Qt = { locale: () => ({ name: 'en_GB' }) };
const Requests = { get: (url, cb) => { if (++n < 20) cb(JSON.stringify({})); } }; // (no results; 20: a loop, stopped)
const fixCityName = c => c;
function reload() { fetchCoordsFromCity('Lisbonn'); } // (as Caelestia's, with a place name set)
$fn
fetchCoordsFromCity('Lisbonn');
console.log(n, JSON.stringify(loc), cc, forecast.length, hourlyForecast.length);")
    [[ $seq == '1 "" null 0 0' ]] || fail "a place not found asked for again at once: $seq (want: 1 \"\" null 0 0)"
else
    skipped "no node: a weather place not found not run"
fi
if command -v node >/dev/null; then
    fn=$(sed -n '/^    function useShared(): bool {$/,/^    }$/p' "$wq" | sed 's/(): bool {/() {/')
    co=$(sed -n '/^    function isCoords(loc: string): bool {$/,/^    }$/p' "$wq" | sed 's/(loc: string): bool {/(loc) {/')
    seq=$(node -e "let file = '';
const sharedForecast = { text: () => file };
$co
const root = { places: { ready: true, name: 'Lisboa' }, location: '38.7,-9.1', fetchId: 0, city: '', weather: null, isCoords };
$fn
const data = { current: { temperature_2m: 13.4, weather_code: 3 }, daily: {} };
const r = [];
r.push(useShared());                                                                    // no file
file = JSON.stringify({ setting: '38.7,-9.1', city: 'X', fetched: Date.now() - 60000, data });
r.push(useShared(), root.weather?.current?.weather_code, root.city);                    // fresh: shown, by the place's name
root.weather = null;
file = JSON.stringify({ setting: '38.7,-9.1', fetched: Date.now() - 80 * 60000, data }); r.push(useShared()); // stale
file = JSON.stringify({ setting: 'Porto', fetched: Date.now(), data }); r.push(useShared());                   // another place
root.location = ''; file = JSON.stringify({ setting: ' ', city: 'Braga', fetched: Date.now(), data });
r.push(useShared(), root.city);                                                         // automatic: Caelestia's city
console.log(r.join(' '));")
    [[ $seq == "false true 3 Lisboa false false true Braga" ]] || fail "the widget's use of Caelestia's forecast: $seq (want: false true 3 Lisboa false false true Braga)"
else
    skipped "no node: the widget's use of Caelestia's forecast not run"
fi

# The bar on the right (Settings: bar.side): the split windows' layout mirrored (drawers/: barEdge), the border's zones
# swapped, the bar's content and its popouts against its inner edge, the wallpaper's frame and the clock's and the
# visualiser's margins on the other side; with it on the left (the run above), none of that
printf '#!/bin/sh\necho "{\\"bar.side\\": \\"right\\"}"\n' >"$t/bin/dots-settings-right"; chmod +x "$t/bin/dots-settings-right"
right=$t/right-dst
cp -as /etc/xdg/quickshell/caelestia "$right"
out=$(HOME=$t DOTS_SETTINGS=$t/bin/dots-settings-right python3 "$t/.local/share/caelestia-overlay/patch.py" /etc/xdg/quickshell/caelestia "$right" 2>&1) ||
    fail "the overlay with the bar on the right failed: $(tail -3 <<<"$out")"
grep -q "WARNING.*bar on the right" <<<"$out" && fail "the bar on the right doesn't fit: $(grep 'bar on the right' <<<"$out")"
{ grep -q 'readonly property string barEdge: "right" // bar_side' "$right/modules/drawers/Drawers.qml" &&
    grep -q 'anchors.right: true // caelestia-overlay: the bar on the right' "$right/modules/drawers/Exclusions.qml" &&
    grep -q 'anchors.left: parent.left // caelestia-overlay: the bar on the right' "$right/modules/bar/BarWrapper.qml" &&
    grep -q 'anchors.right: parent.right // caelestia-overlay: out of the bar on the right' "$right/modules/bar/popouts/ClipWrapper.qml" && grep -q 'enabled: content.isDetached // caelestia-overlay: bar_side' "$right/modules/bar/popouts/ClipWrapper.qml" &&
    grep -q 'anchors.rightMargin: bar?.exclusiveZone ?? 0 // caelestia-overlay: the bar on the right' "$right/modules/background/Background.qml" &&
    grep -q 'Behavior on anchors.rightMargin' "$right/modules/background/Visualiser.qml"; } || fail "the bar on the right not laid out for it"
grep -q 'readonly property string barEdge: "left" // bar_side' "$dst/modules/drawers/Drawers.qml" || fail "the bar on the right with Settings saying left"
new=$(lint_new /etc/xdg/quickshell/caelestia "$right")
[[ -z $new ]] || fail "the patched QML, the bar on the right, uses what Caelestia doesn't have (qmllint): $new"

# (set in Settings first on its Taskbar page and on Home's Look card, not again at the end of Panels)
{ grep -q 'key: "bar.side"' "$dst/modules/nexus/pages/panels/TaskbarPanel.qml" && grep -q 'key: "bar.side"' "$dst/modules/nexus/pages/AgrosHome.qml" &&
    grep -q 'skipKeys: \["bar.side"\]' "$dst/modules/nexus/pages/PanelsPage.qml"; } || fail "the bar's position not on Settings' Taskbar page and Home"
# (and moving it rebuilds: the build's checksum has it, as it has the caelestia.* settings)
grep -qF 'startswith("caelestia.") or . == "bar.side"' "$here/.local/bin/caelestia-overlay" || fail "moving the bar in Settings doesn't rebuild the shell"

# ...along the top or bottom: the bar turned a quarter, its icons and texts upright, its popouts under or over it, the
# zones and the wallpaper's frame on its edge, the dock's open apps right of its pins; a top bar's clock opens the dashboard
for side in top bottom; do
    printf '#!/bin/sh\necho "{\\"bar.side\\": \\"%s\\"}"\n' "$side" >"$t/bin/dots-settings-$side"; chmod +x "$t/bin/dots-settings-$side"
    across=$t/$side-dst
    cp -as /etc/xdg/quickshell/caelestia "$across"
    out=$(HOME=$t DOTS_SETTINGS=$t/bin/dots-settings-$side python3 "$t/.local/share/caelestia-overlay/patch.py" /etc/xdg/quickshell/caelestia "$across" 2>&1) ||
        fail "the overlay with the bar along the $side failed: $(tail -3 <<<"$out")"
    grep -q "WARNING.*bar on the right, top or bottom" <<<"$out" && fail "the bar along the $side doesn't fit: $(grep 'bar on the right' <<<"$out")"
    { grep -q "readonly property string barEdge: \"$side\" // bar_side" "$across/modules/drawers/Drawers.qml" &&
        grep -q "anchors.$side: true // caelestia-overlay: the bar along the $side" "$across/modules/drawers/Exclusions.qml" &&
        grep -q 'rotation: -90' "$across/modules/bar/BarWrapper.qml" &&
        (($(grep -rc 'rotation: 90 // caelestia-overlay: upright' "$across/modules/bar" | awk -F: '{s += $2} END {print s}') >= 17)) &&
        grep -q "anchors.$side: parent.$side // caelestia-overlay: out of the bar along the $side" "$across/modules/bar/popouts/ClipWrapper.qml" &&
        grep -q "anchors.${side}Margin: bar?.exclusiveZone ?? 0 // caelestia-overlay: the bar along the $side" "$across/modules/background/Background.qml" &&
        grep -q "Behavior on anchors.${side}Margin" "$across/modules/background/Visualiser.qml" &&
        grep -q 'readonly property bool pinsFirst: true' "$across/modules/bar/components/Dock.qml"; } || fail "the bar along the $side not laid out for it"
    if [[ $side == top ]]; then grep -q 'clockDashboard = true;' "$across/modules/bar/Bar.qml" || fail "a top bar's clock doesn't open the dashboard"
    else grep -q 'clockDashboard' "$across/modules/bar/Bar.qml" && fail "a bottom bar's clock opens the dashboard"; fi
    new=$(lint_new /etc/xdg/quickshell/caelestia "$across")
    [[ -z $new ]] || fail "the patched QML, the bar along the $side, uses what Caelestia doesn't have (qmllint): $new"
done

# The lock screen says how many notifications came, not what they say (a one-time code read off a locked screen):
# AgrOS's shell.json turns on Caelestia's lock.hideNotifs, and its notification list there still goes by it
python3 -c 'import json, sys; sys.exit(json.load(open(sys.argv[1]))["lock"].get("hideNotifs") is not True)' \
    "$here/.config/caelestia/shell.json" || fail "the lock screen shows what notifications say (shell.json: lock.hideNotifs not on)"
lock_hides_notifs() { grep -q '^ *visible: !Config.lock.hideNotifs$' <<<"$(sed -n '/^ *StyledListView {$/,/^ *delegate: NotifGroup {}$/p' "$1")"; }
# The dock shown anew when an app's icon or name changes, not its file's id alone: your own copy of an app's file (Equibop
# as Discord, VSCodium's logo) has the package's id, and the dock kept the package's icon
grep -q 'i.entry?.icon ?? "", i.entry?.name ?? ""' "$dst/modules/bar/components/Dock.qml" ||
    fail "the dock's change key misses an app's icon and name: your own app files' icons kept the package's"
lock_hides_notifs "$dst/modules/lock/NotifDock.qml" ||
    fail "the lock screen's notification list doesn't go by lock.hideNotifs: $(grep -n 'hideNotifs\|NotifGroup' "$dst/modules/lock/NotifDock.qml")"

# The lock's own PAM config (Caelestia's assets/pam.d/passwd, read from the shell's folder): pam_unix and pam_faillock without
# their failure delay (a wrong password said at once), pam_faillock's lines kept; the installed Caelestia's left as it is
p=$dst/assets/pam.d/passwd
[[ -f $p && ! -L $p ]] || fail "the lock's PAM config not the overlay's"
grep -qE '^auth\s.*pam_unix\.so.*\bnodelay\b' "$p" || fail "the lock's pam_unix still has its failure delay: $(cat "$p")"
[[ $(grep -c pam_faillock.so "$p") == 3 && $(grep -cE '^auth\s.*pam_faillock\.so.*\bnodelay$' "$p") == 3 ]] ||
    fail "the lock's pam_faillock lines not kept, or still with their failure delay: $(cat "$p")"
diff <(sed 's/ nodelay$//' "$p") /etc/xdg/quickshell/caelestia/assets/pam.d/passwd >/dev/null ||
    fail "the lock's PAM config changed beyond nodelay: $(diff <(sed 's/ nodelay$//' "$p") /etc/xdg/quickshell/caelestia/assets/pam.d/passwd)"
# ...and against Caelestia's main (its assets/pam.d/passwd as of 2026-11), patch.py on a copy of that file alone
mkdir -p "$t/main/assets/pam.d" "$t/main-dst/assets/pam.d"
printf '%s\n' '#%PAM-1.0' '' 'auth    required                    pam_faillock.so     preauth' \
    'auth    [success=1 default=bad]     pam_unix.so         nullok' 'auth    [default=die]               pam_faillock.so     authfail' \
    'auth    required                    pam_faillock.so     authsucc' >"$t/main/assets/pam.d/passwd"
ln -s "$t/main/assets/pam.d/passwd" "$t/main-dst/assets/pam.d/passwd"
out=$(DOTS_SETTINGS=$t/bin/dots-settings python3 "$here/.local/share/caelestia-overlay/patch.py" "$t/main" "$t/main-dst" 2>&1) || true
{ grep -q "^Patched: lock screen: a wrong password said at once" <<<"$out" &&
    grep -qE '^auth\s.*pam_unix\.so\s+nullok nodelay$' "$t/main-dst/assets/pam.d/passwd" &&
    grep -qE '^auth\s.*pam_faillock\.so\s+preauth nodelay$' "$t/main-dst/assets/pam.d/passwd"; } ||
    fail "the lock's PAM change doesn't fit Caelestia's main: $(grep 'wrong password' <<<"$out")"
# ...its utilities panel's shouldBeActive (main names its own part showUtils, as of 2026-11: the sidebar's whole chain,
# the four windows and the bar's side were skipped with it) and its wallpaper (drawn by WallpaperImpl, whose source is
# its own): copies of the installed files made as main has them. (Only while the installed one is older: from 2.6.0 the
# installed files have both, and the checks above patched them as they are)
m=$t/main2 mu=modules/utilities/Wrapper.qml mw=modules/background/Wallpaper.qml mb=modules/background/Background.qml
if grep -q '^    readonly property bool shouldBeActive: screenState.sidebar || (' "/etc/xdg/quickshell/caelestia/modules/utilities/Wrapper.qml"; then
    mr=modules/utilities/cards/Record.qml
    mkdir -p "$m/src/${mu%/*}" "$m/src/${mw%/*}" "$m/src/${mr%/*}" "$m/src/services"
    cp "/etc/xdg/quickshell/caelestia/$mr" "$m/src/$mr"
    sed 's/^    readonly property bool shouldBeActive: screenState.sidebar || (\(screenState.utilities.*\))$/    readonly property bool showUtils: \1\n    readonly property bool shouldBeActive: screenState.sidebar || showUtils/' \
        "/etc/xdg/quickshell/caelestia/$mu" >"$m/src/$mu"
    grep -q 'shouldBeActive: screenState.sidebar || showUtils$' "$m/src/$mu" || fail "test setup: the utilities panel's shouldBeActive not found"
    cp "/etc/xdg/quickshell/caelestia/$mb" "$m/src/$mb"
    printf '%s\n' 'import QtQuick' 'import qs.components.widgets' 'import qs.services' '' 'Item {' '    id: root' '' \
        '    property bool completed' '' '    Component.onCompleted: completed = true' '' '    WallpaperImpl {' '        id: impl' '' \
        '        anchors.fill: parent' '    }' '}' >"$m/src/$mw"
    cp -as "$m/src" "$m/dst"
    out=$(DOTS_SETTINGS=$t/bin/dots-settings python3 "$here/.local/share/caelestia-overlay/patch.py" "$m/src" "$m/dst" 2>&1) || true
    { grep -q '^Patched: notification sidebar without quick settings$' <<<"$out" &&
        grep -q '^    readonly property bool shouldBeActive: showUtils$' "$m/dst/$mu"; } ||
        fail "the utilities panel's change doesn't fit Caelestia's main: $(grep 'without quick settings' <<<"$out")"
    { grep -q '^Patched: a wallpaper of its own for each screen$' <<<"$out" && grep -q '^        source: root.source // ' "$m/dst/$mw" &&
        grep -q '^    property string source: typeof own === "string"' "$m/dst/$mw"; } ||
        fail "the screens' own wallpapers don't fit Caelestia's main: $(grep 'wallpaper of its own' <<<"$out")"
fi

# Every member of Caelestia's services (Hypr.focusWorkspace, Colours.palette...) the overlay's code uses is still there:
# a renamed one patches in fine and reads as undefined without an error (with Hypr.usingLua gone, as Caelestia plans,
# the dock's clicks went down a branch for the old config language)
gone=$(python3 -I - /etc/xdg/quickshell/caelestia "$here/.local/share/caelestia-overlay" <<'P'
import glob, os, re, sys
src, overlay = sys.argv[1:]
used = {}
for f in glob.glob(overlay + "/*.qml") + glob.glob(overlay + "/drawers/*.qml") + [overlay + "/patch.py"]:
    if os.path.basename(f) == "AgrosAmoled.qml":  # (only for a Caelestia whose Colours is C++, Caelestia.Scheme's)
        continue
    code = re.sub(r"//.*|^\s*#.*", "", open(f, encoding="utf-8").read(), flags=re.M)  # (not comments)
    code = re.sub(r"^def modern\(.*?(?=^\S)", "", code, flags=re.M | re.S)  # (its names: the next Caelestia's)
    for m in re.finditer(r"\b([A-Z]\w*)\.([a-z]\w*)\b", code):
        used.setdefault(m.group(1), set()).add(m.group(2))
gone = []
for path in glob.glob(src + "/services/*.qml"):
    name, text = os.path.basename(path)[:-4], open(path, encoding="utf-8").read()
    if name in used and "Singleton" in text:
        have = set(re.findall(r"^\s*(?:readonly |required |default )*(?:property\s+\S+\s+|function\s+|signal\s+)(\w+)", text, re.M))
        gone += [f"{name}.{m}" for m in sorted(used[name] - have - {"qml"})]  # (services/Hypr.qml: a file name)
print(*gone)
P
)
[[ -z $gone ]] || fail "the overlay uses what Caelestia no longer has: $gone"

# Each feature off alone: the others still fit (one that needs it goes off with it, saying so), with the bar on the left
# and on the bottom, AgrOS's default (with the dock, the Scroll Lock icon or the clock's digits off, the bar went back
# to the left, a change that "no longer fits")
src=/etc/xdg/quickshell/caelestia
cat >"$t/bin/dots-settings-bottom" <<S
#!/bin/sh
echo "{\"bar.side\": \"bottom\", \"caelestia.\$(cat "$t/off")\": false}"
S
chmod +x "$t/bin/dots-settings-bottom"
# The Settings app's switches say what turning one off turns off too (--list's also_off): one the four windows need
# (the sidebar without the utilities panel, which the sidebar's shape needs) takes them and the bar's place with it;
# the bar's place, nothing. The four windows' panel behaviours have no switch of their own (theirs)
python3 "$here/.local/share/caelestia-overlay/patch.py" --list | python3 -c '
import json, sys
a = {f["id"]: f.get("also_off", []) for f in json.load(sys.stdin)}
assert "bar_menu" not in a and "sidebar_shape" not in a and "split_windows" in a, sorted(a)
n = a["sidebar_notifs_only"]
assert any("four windows" in x for x in n) and any("bar on the right" in x for x in n) and not any("sidebar: no divider" in x for x in n), n
assert any("bar on the right" in x for x in a["split_windows"]) and not a["bar_side"], (a["split_windows"], a["bar_side"])
' || fail "the Settings app not told what a switch turns off with it (patch.py --list's also_off)"
for f in $(python3 "$here/.local/share/caelestia-overlay/patch.py" --list | python3 -c 'import json, sys; print(*(f["id"] for f in json.load(sys.stdin)))'); do
    echo "$f" >"$t/off"; rm -rf "$t/one"; cp -as "$src" "$t/one"
    out=$(DOTS_SETTINGS=$t/bin/dots-settings-bottom python3 "$here/.local/share/caelestia-overlay/patch.py" "$src" "$t/one" 2>&1) ||
        fail "with $f off, the bar on the bottom: $(grep '^WARNING' <<<"$out")"
    rm -rf "$t/one"; cp -as "$src" "$t/one"
    out=$(DOTS_SETTINGS=$t/bin/dots-settings python3 "$here/.local/share/caelestia-overlay/patch.py" "$src" "$t/one" 2>&1) ||
        fail "with $f off: $(grep '^WARNING' <<<"$out")"
    # The dock off: the rest of the bar as it was (its place kept as space, Caelestia's own entries all there)
    if [[ $f == dock ]]; then
        bar=$t/one/modules/bar/Bar.qml
        grep -q 'Layout.fillHeight: true' <<<"$(grep -A3 'roleValue: "dock"' "$bar")" || fail "dock off: its place isn't kept as space"
        for e in logo workspaces tray clock statusIcons power; do
            grep -q "roleValue: \"$e\"" "$bar" || fail "dock off: the bar lost its $e"
        done
        grep -q 'Dock {' "$bar" && fail "dock off: the dock is still in the bar"
    fi
done
rm -rf "$t/one" "$t/off"
# A folder a feature writes into gone (a Caelestia update moved it): that feature skipped before it writes anything, not
# its other files left patched (the bar used a Dock never made, and the whole shell didn't load)
cp -as "$src" "$t/one"; rm -r "$t/one/modules/bar/components"
out=$(DOTS_SETTINGS=$t/bin/dots-settings python3 "$here/.local/share/caelestia-overlay/patch.py" "$src" "$t/one" 2>&1) || true
grep -q '^WARNING: bar dock skipped, .*(modules/bar/components/ not found)$' <<<"$out" ||
    fail "a feature's folder gone not said: $(grep 'bar dock' <<<"$out")"
grep -q 'Dock {' "$t/one/modules/bar/Bar.qml" && fail "a feature's folder gone: its other files still patched (Bar.qml's Dock)"
rm -rf "$t/one"
# An update that fits the anchors but changed around them: never patched over the wrong thing. A section put after the
# weather's "coming soon" card stays (only the card is swapped, not all up to the Units comment), and a new file of the
# overlay's that Caelestia now has its own of skips that feature (not written over Caelestia's)
cp -R "$src" "$t/mut-src"
sed -i 's|^        // Units$|        // Forecast\n        SectionHeader {\n            text: "agros-test-section"\n        }\n\n&|' \
    "$t/mut-src/modules/nexus/pages/LanguageAndRegion.qml"
grep -q agros-test-section "$t/mut-src/modules/nexus/pages/LanguageAndRegion.qml" || fail "test setup: the Units comment not found"
echo '// Caelestia: agros-test-own' >"$t/mut-src/services/ScrollLock.qml"
cp -as "$t/mut-src" "$t/one"
out=$(DOTS_SETTINGS=$t/bin/dots-settings python3 "$here/.local/share/caelestia-overlay/patch.py" "$t/mut-src" "$t/one" 2>&1) || true
grep -q '^Patched: settings: weather location picker' <<<"$out" || fail "the weather picker didn't fit with a section after it: $out"
grep -q agros-test-section "$t/one/modules/nexus/pages/LanguageAndRegion.qml" || fail "the weather picker cut out the section after it"
grep -q "^WARNING: Scroll Lock icon skipped, .*(services/ScrollLock.qml is Caelestia's own now)$" <<<"$out" ||
    fail "Caelestia's own ScrollLock.qml not said: $(grep 'Scroll Lock' <<<"$out")"
grep -q agros-test-own "$t/one/services/ScrollLock.qml" || fail "Caelestia's own ScrollLock.qml written over"
rm -rf "$t/one" "$t/mut-src"
# Window peek works on the dock's and the workspace preview's popouts: with one of them off it's still in, with both
# off it's off too, and the four windows it's one with (said so: off by choice), not a patch that no longer fits
cat >"$t/bin/two-off" <<'S'
#!/bin/sh
echo '{"caelestia.dock": false, "caelestia.workspace_preview": false}'
S
chmod +x "$t/bin/two-off"; rm -rf "$t/one"; cp -as "$src" "$t/one"
out=$(DOTS_SETTINGS=$t/bin/two-off python3 "$here/.local/share/caelestia-overlay/patch.py" "$src" "$t/one" 2>&1) ||
    fail "with the dock and the workspace preview off: $(grep '^WARNING' <<<"$out")"
grep -q '^Off: the shell in four windows.*(needs bar dock and workspace previews on hover)$' <<<"$out" ||
    fail "window peek (the four windows) not off with both its previews off: $(grep 'four windows' <<<"$out")"
rm -rf "$t/one"
# The dock off by you and the workspace preview not fitting: window peek's warning names only the one that didn't fit
printf '#!/bin/sh\necho %s\n' "'{\"caelestia.dock\": false}'" >"$t/bin/dock-off"; chmod +x "$t/bin/dock-off"
sed 's/^def workspace_preview(/def workspace_preview(*a):\n    raise LookupError("gone")\n\n\ndef _unused_workspace_preview(/' \
    "$here/.local/share/caelestia-overlay/patch.py" >"$t/patch-wp.py"; cp -as "$src" "$t/one"
out=$(DOTS_SETTINGS=$t/bin/dock-off python3 "$t/patch-wp.py" "$src" "$t/one" 2>&1) || true
# (window peek one with the four windows: their warning says so, by its name)
grep -q "^WARNING: the shell in four windows.* skipped, .*window peek[^,]*, it needs .*: workspace previews on hover didn't fit, bar dock turned off" <<<"$out" ||
    fail "window peek's warning doesn't tell the skipped from the turned off: $(grep 'four windows' <<<"$out")"
rm -rf "$t/one"
# ...and one whose patch crashed is said as failed, with its error, not as not fitting
sed -i 's/raise LookupError("gone")/raise ValueError("broke")/' "$t/patch-wp.py"; cp -as "$src" "$t/one"
out=$(DOTS_SETTINGS=$t/bin/dock-off python3 "$t/patch-wp.py" "$src" "$t/one" 2>&1) || true
grep -q "^WARNING: the shell in four windows.* skipped, .*window peek[^,]*, it needs .*: workspace previews on hover failed (ValueError: broke), bar dock turned off" <<<"$out" ||
    fail "window peek's warning says a crashed patch didn't fit: $(grep 'four windows' <<<"$out")"
rm -rf "$t/one" "$t/patch-wp.py"

for _ in 1 2 3; do run >/dev/null & done; wait
[[ -f $dst/shell.qml ]] || fail "runs at once lost the folder"
[[ $(ls "$t/.config/quickshell") == $'caelestia\ncaelestia.lock' ]] || fail "temp folders left: $(ls "$t/.config/quickshell")"

# One patch that crashes (not a missing anchor): only it is skipped
p=$t/.local/share/caelestia-overlay/patch.py
cp "$p" "$t/patch.orig"
python3 - "$p" <<'P'
import re, sys
s = open(sys.argv[1]).read()
first = re.search(r"^FEATURES = [([]\n\s*\(\"[^\"]+\", (\w+)\)", s, re.M).group(1)
s = s.replace(f"def {first}(", f"def {first}(*a):\n    raise OSError('boom')\n\ndef _unused_{first}(", 1)
open(sys.argv[1], "w").write(s)
P
out=$(run) || true
[[ $(grep -c '^WARNING' <<<"$out") == 1 ]] || fail "a crashing patch didn't skip only itself: $out"
(($(grep -c '^Patched' <<<"$out") > 20)) || fail "a crashing patch dropped the others"
# A patch that doesn't fit: what needs it is skipped with it and said so (in the skipped changes' notification), not
# "Off" as if turned off
cp "$t/patch.orig" "$p"
sed -i 's/^def sidebar_shape(/def sidebar_shape(*a):\n    raise LookupError("gone")\n\n\ndef _unused_sidebar_shape(/' "$p"
out=$(run) || true
# (the sidebar's shape one with the four windows: they're skipped with it, and the bar's place, which needs them)
grep -q '^the shell in four windows.* skipped' "$skipped" && grep -q '^the bar on the right.* skipped' "$skipped" ||
    fail "what needs a skipped patch not said as skipped: $out"
grep -q '^Off:' <<<"$out" && fail "what needs a skipped patch said as turned off: $(grep '^Off:' <<<"$out")"

# patch.py itself broken (failing once it has patched: its copies left in the new folder): Caelestia as it comes (links
# only, no patched copies, old or new), and said so
cp "$t/patch.orig" "$p"; run >/dev/null
sed -i 's/^sys\.exit(0 if ok else 3)$/raise RuntimeError("broken")/' "$p"; touch "$dst/marker"
grep -q 'RuntimeError("broken")' "$p" || fail "test setup: patch.py's last line not found"
if run >/dev/null; then fail "a broken patch.py reported success"; fi
[[ -e $dst/marker ]] && fail "a broken patch.py kept the old patched folder"
[[ -z $(find "$dst" -type f) ]] || fail "a broken patch.py left patched files: $(find "$dst" -type f | head -3)"
[[ -L $dst/shell.qml ]] || fail "a broken patch.py left no shell"
grep -q "without your changes" "$skipped" || fail "a broken patch.py wasn't reported"
# ...also after a patch that didn't fit (its WARNING already out): not taken for a run that got to the end, the features
# after the crash never applied and marked built
cp "$t/patch.orig" "$p"; run >/dev/null
sed -i 's/^def sidebar_shape(/def sidebar_shape(*a):\n    raise LookupError("gone")\n\n\ndef _unused_sidebar_shape(/; s/^sys\.exit(0 if ok else 3)$/raise RuntimeError("broken")/' "$p"
if run >/dev/null; then fail "a patch.py broken after a skipped patch reported success"; fi
[[ -z $(find "$dst" -type f) && ! -e $dst/.agros-built ]] || fail "a patch.py broken after a skipped patch: its half-patched folder kept"
grep -q "without your changes" "$skipped" || fail "a patch.py broken after a skipped patch wasn't reported: $(cat "$skipped")"

# --without-changes (caelestia-restart's, with the shell stopped: its config never loaded on them): Caelestia as it
# comes, why written down, not marked built (the next build puts the changes back), done as asked (exit 0)
cp "$t/patch.orig" "$p"; run >/dev/null || fail "the overlay failed again with patch.py back"
out=$(HOME=$t XDG_STATE_HOME=$t/state PATH=$t/bin:$PATH DOTS_SETTINGS=$t/bin/dots-settings CAELESTIA_REBUILDING=1 \
    "$here/.local/bin/caelestia-overlay" --without-changes "it didn't load" 2>&1) || fail "--without-changes failed: $out"
[[ -z $(find "$dst" -type f) && -L $dst/shell.qml ]] || fail "--without-changes left changes: $(find "$dst" -type f | head -3)"
[[ $(cat "$skipped") == "it didn't load" ]] || fail "--without-changes: why not written down: $(cat "$skipped")"
grep -q '^Patched' <<<"$(run)" || fail "after --without-changes, the next build didn't put the changes back"

# Every patch fitting but leaving QML that doesn't parse (a whole shell that wouldn't start): Caelestia as it comes
if command -v /usr/lib/qt6/bin/qmllint qmllint6 >/dev/null 2>&1; then
    cp -R "$here/.local/share/caelestia-overlay/." "$t/.local/share/caelestia-overlay/"
    mv "$t/.local/share/caelestia-overlay/patch.py" "$t/.local/share/caelestia-overlay/real_patch.py"
    cat >"$t/.local/share/caelestia-overlay/patch.py" <<'P'
import pathlib, subprocess, sys
r = subprocess.run([sys.executable, str(pathlib.Path(__file__).with_name("real_patch.py")), *sys.argv[1:]])
f = next(p for p in pathlib.Path(sys.argv[2]).rglob("*.qml") if p.is_file() and not p.is_symlink())
f.write_text(f.read_text() + "\n}}} {{ broken\n")
sys.exit(r.returncode)
P
    out=$(run) && fail "broken QML wasn't caught: $(tail -3 <<<"$out")"
    [[ -z $(find "$dst" -type f) ]] || fail "broken QML was kept: $(find "$dst" -type f | head -3)"
    grep -q "broken QML" "$skipped" || fail "broken QML wasn't reported: $(cat "$skipped")"
fi
# Caelestia's main (its next release: a change there that a patch no longer fits shows here first), its QML as it installs
# it (the folders its CMakeLists.txt installs): every patch fits, and adds nothing to qmllint's findings. Needs the network.
# What doesn't is said (ahead, lib.sh), not a failure: the installed Caelestia's checks above are the ones that count
on_main() {
    local dirs d out new
    dirs=$(sed -n 's/^ *foreach(dir \(.*\))$/\1/p' "$t/head-git/CMakeLists.txt")
    [[ -n $dirs ]] || { ahead "Caelestia's main: the folders it installs not found in its CMakeLists.txt"; return 0; }
    mkdir "$t/head-src"
    for d in $dirs shell.qml; do cp -R "$t/head-git/$d" "$t/head-src/"; done
    cp -as "$t/head-src" "$t/head-dst"
    # (what doesn't fit said, and the rest checked all the same: that build is what a machine gets once main is out,
    # the features that need a skipped one off with it, and it must still load)
    out=$(DOTS_SETTINGS=$t/bin/dots-settings python3 "$here/.local/share/caelestia-overlay/patch.py" "$t/head-src" "$t/head-dst" 2>&1) ||
        ahead "patches no longer fit Caelestia's main: $(grep '^WARNING\|Traceback' <<<"$out" | paste -sd' ')"
    grep -q '^Traceback' <<<"$out" && return 0
    # ...and where it has a feature of its own the overlay steps aside: the sidebar's shortcut mode is its, not added twice
    # (in the split shell's Controller.qml when that patch fits: Interactions.qml is AgrOS's own there)
    local logic=$t/head-dst/modules/drawers/Interactions.qml
    [[ -e $t/head-dst/modules/drawers/Controller.qml ]] && logic=$t/head-dst/modules/drawers/Controller.qml
    grep -q 'property bool sidebarShortcutActive' "$t/head-src/modules/drawers/Interactions.qml" &&
        [[ $(grep -c 'property bool sidebarShortcutActive' "$logic") == 1 ]] ||
        ahead "on Caelestia's main, the sidebar's shortcut mode not Caelestia's own"
    # ...and the launcher closing closes the utilities panel there too (unless hovered)
    grep -q 'root.screenState.utilities = false' <<<"$(sed -n '/^        function onLauncherChanged() {$/,/^        }$/p' \
        "$logic")" || ahead "on Caelestia's main, the launcher closing leaves the utilities panel open"
    # ...and its lock screen still hides what notifications say by lock.hideNotifs
    lock_hides_notifs "$t/head-dst/modules/lock/NotifDock.qml" || ahead "on Caelestia's main, the lock screen's notifications don't go by lock.hideNotifs"
    # ...in its own names (patch.py's legacy/modern): none of 2.6.0's m3 colours left in what it wrote, and its
    # Caelestia.Scheme imported wherever that uses Colours or Wallpapers (without, the file doesn't load: no shell)
    local f
    while IFS= read -r f; do
        grep -q 'alette\.m3' "$f" && ahead "on Caelestia's main, ${f#"$t/head-dst/"} has 2.6.0's colour names"
        grep -qE '\b(Colours|Wallpapers)\.' "$f" && ! grep -qx 'import Caelestia.Scheme' "$f" &&
            ahead "on Caelestia's main, ${f#"$t/head-dst/"} uses Colours without importing Caelestia.Scheme"
    done < <(find "$t/head-dst" -name '*.qml' -type f)
    new=$(lint_new "$t/head-src" "$t/head-dst")
    [[ -z $new ]] || ahead "on Caelestia's main, the patched QML uses what it doesn't have (qmllint): $(paste -sd' ' <<<"$new")"
}
if timeout 120 git clone -q --depth 1 https://github.com/caelestia-dots/shell "$t/head-git" 2>/dev/null; then
    on_main
else
    ahead "Caelestia's main couldn't be fetched: not checked"
fi
# The HDR previews' shader: its compiled .qsb is the .frag's (Qt's qsb, where there's one), and goes out with every
# feature that ships AgrosHdr.qml, with the effect that loads it from beside itself (HdrPreview.qml) and the settings
# AgrosHdr reads the screen's gamma and tone points from (DotsSettings.qml)
o=$here/.local/share/caelestia-overlay
if [[ -x /usr/lib/qt6/bin/qsb ]]; then
    /usr/lib/qt6/bin/qsb --qt6 -o "$t/hdr-preview.frag.qsb" "$o/hdr-preview.frag" 2>"$t/qsb.err" || fail "the HDR previews' shader doesn't compile: $(cat "$t/qsb.err")"
    cmp -s "$t/hdr-preview.frag.qsb" "$o/hdr-preview.frag.qsb" || fail "hdr-preview.frag.qsb isn't hdr-preview.frag compiled (qsb --qt6 -o hdr-preview.frag.qsb hdr-preview.frag)"
fi
[[ $(grep -c '"services/AgrosHdr.qml"' "$o/patch.py") == "$(grep -c '"services/HdrPreview.qml", "services/hdr-preview.frag.qsb", "services/DotsSettings.qml"' "$o/patch.py")" ]] ||
    fail "AgrosHdr.qml shipped somewhere without its effect, shader and settings (services/HdrPreview.qml, hdr-preview.frag.qsb, DotsSettings.qml)"
grep -qF 'fragmentShader: Qt.resolvedUrl("hdr-preview.frag.qsb")' "$o/HdrPreview.qml" || fail "HdrPreview.qml doesn't load its shader from beside itself"
# (the uniforms the shader takes are the effect's properties, by name)
for u in saturation gamma points tone; do
    grep -qE "^    (float|mat4) $u;" "$o/hdr-preview.frag" && grep -qE "readonly property (real|matrix4x4) $u:" "$o/HdrPreview.qml" ||
        fail "hdr-preview.frag's $u isn't HdrPreview.qml's"
done
ok_line caelestia-overlay
