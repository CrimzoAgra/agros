#!/usr/bin/env python3
# Applies the caelestia-overlay changes to a linked copy of Caelestia (made by caelestia-overlay).
# Each feature is all-or-nothing: if any anchor is missing (new Caelestia version), that feature
# is skipped and the original files stay linked.
#   usage: patch.py <installed caelestia dir> <overlay dir>   "Patched:", "Off:" or "WARNING: ... skipped" per feature
#                                                             (exit 3 when one was skipped: caelestia-overlay keeps the
#                                                             WARNING lines for agros-check)
#          patch.py --list   the features as JSON (the Settings app's Features page, settings caelestia.<id>)
import hashlib
import json
import os
import pwd
import re
import shutil
import subprocess
import sys
import tempfile

here = os.path.dirname(os.path.abspath(__file__))


# Caelestia after 2.6.0: its colours in C++ (import Caelestia.Scheme, no services/Colours.qml), their names without
# "m3" (m3onSurface: onSurface), Wallpapers.actualCurrent its currentCommitted. The features are written in 2.6.0's
# names: read() shows them its files so and write() turns them back (exact: that Caelestia has no m3 names of its own),
# importing Caelestia.Scheme where they're used
def scheme_module():
    return not os.path.exists(os.path.join(src, "services/Colours.qml"))


def legacy(text):
    return re.sub(r"\b(t?[pP]alette\.)(?!m3)([a-z]\w*)", r"\1m3\2", text) if scheme_module() else text


def modern(rel, text):
    if not scheme_module() or not rel.endswith(".qml"):
        return text
    text = re.sub(r"\b(t?[pP]alette\.)m3([a-z]\w*)", r"\1\2", text)
    text = text.replace("Wallpapers.actualCurrent", "Wallpapers.currentCommitted")  # (the one set, not a preview)
    if re.search(r"\b(?:Colours|Wallpapers)\.", text) and "import Caelestia.Scheme\n" not in text:
        text = re.sub(r"^import ", "import Caelestia.Scheme\nimport ", text, count=1, flags=re.M)
    return text


def read(rel):
    """The file as it stands: an earlier feature's version if one changed it, else Caelestia's. So features that
    change the same file stack (each one builds on the ones before)."""
    path = os.path.join(dst, rel)
    if os.path.lexists(path) and not os.path.islink(path):
        with open(path, encoding="utf-8") as f:
            return legacy(f.read())
    try:
        with open(os.path.join(src, rel), encoding="utf-8") as f:
            return legacy(f.read())
    except FileNotFoundError:
        raise LookupError(f"{rel} not found") from None  # moved or gone: this feature is skipped, not the whole build


def palette_has_shadow():
    # 2.7.0's colour scheme has no shadow colour: its Elevation.qml uses "black" where 2.6.0's used
    # Colours.palette.m3shadow. Features writing a shadow colour use "black" instead, where it is missing
    try:
        return "Colours.palette.m3shadow" in read("components/effects/Elevation.qml")
    except LookupError:
        return True


def first(*rels):
    """The first of these files that exists (Caelestia moves files between versions)"""
    for rel in rels:
        if os.path.exists(os.path.join(src, rel)):
            return rel
    raise LookupError(f"{rels[0]} not found")


def swap(text, old, new, what):
    """text with old (which must be there exactly once) replaced by new; LookupError(what) if not."""
    if text.count(old) != 1:
        raise LookupError(what)
    return text.replace(old, new)


def swap_one_of(text, olds, new, what):
    """swap() for the first of olds that's there (a newer Caelestia worded it differently); new: a function of the one
    found, giving its replacement"""
    for old in olds:
        if text.count(old) == 1:
            return text.replace(old, new(old))
    raise LookupError(what)


def insert(text, anchor, new, before=True):
    if text.count(anchor) != 1:
        raise LookupError(anchor.strip().splitlines()[0])
    return text.replace(anchor, new + anchor if before else anchor + new, 1)


def swap_block(text, head, new, what, must=""):
    """text with the QML block starting at head (unique; its first "{" opens the block) up to its closing brace's line
    replaced by new. Only the head has to match, not every line inside (which an update may well touch); must: text
    the block has to hold, so it's still the block meant"""
    if text.count(head) != 1:
        raise LookupError(what)
    start = text.rfind("\n", 0, text.index(head)) + 1
    i, depth = text.index("{", text.index(head)), 0
    for i in range(i, len(text)):
        depth += {"{": 1, "}": -1}.get(text[i], 0)
        if depth == 0:
            break
    else:
        raise LookupError(what)
    end = text.find("\n", i) + 1 or len(text)
    if must not in text[start:end]:
        raise LookupError(what)
    return text[:start] + new + text[end:]


def drop_after(text, anchor, line, what):
    """text without the first line equal to line (stripped) in the 6 lines after the unique anchor"""
    if text.count(anchor) != 1:
        raise LookupError(what)
    pos = text.index(anchor) + len(anchor)
    for _ in range(6):
        nl = text.find("\n", pos)
        if nl < 0:
            break
        if text[pos:nl].strip() == line:
            return text[:pos] + text[nl + 1:]
        pos = nl + 1
    raise LookupError(what)


def append_block(text, block):
    text = text.rstrip()
    if not text.endswith("}"):
        raise LookupError("closing brace")
    return text[: text.rfind("}")] + block


def own(name):
    """One of my files in the overlay dir (a whole new component, not a patch); a compiled shader (.qsb) as bytes."""
    if name.endswith(".qsb"):
        with open(os.path.join(here, name), "rb") as f:
            return f.read()
    with open(os.path.join(here, name), encoding="utf-8") as f:
        return f.read()


def components(*rels):
    """My whole new components (each the overlay's file of the same name) at rels, as files for write(). A Caelestia
    with a file of its own at one skips the feature: written over, Caelestia's parts that use it got mine"""
    for rel in rels:
        if os.path.lexists(os.path.join(src, rel)):
            raise LookupError(f"{rel} is Caelestia's own now")
    return {rel: own(os.path.basename(rel)) for rel in rels}


def write(files):
    # Every file's folder there first: one gone (a Caelestia update moved it) skips the feature before anything is
    # written, not after its other files were (the bar then used a part never made, and the whole shell didn't load)
    for rel in files:
        if not os.path.isdir(os.path.dirname(os.path.join(dst, rel))):
            raise LookupError(f"{os.path.dirname(rel)}/ not found")
    for rel, content in files.items():
        path = os.path.join(dst, rel)
        if os.path.lexists(path):
            os.remove(path)  # a link to the installed file: replace it, never write through it
        if isinstance(content, bytes):
            with open(path, "wb") as f:
                f.write(content)
            continue
        with open(path, "w", encoding="utf-8") as f:
            f.write(modern(rel, content))


def launcher():
    # Super menu: hover an app for its heart (favourite) and thumbtack (dock pin) buttons (appitem-block.qml, beside
    # this); its favouriteIcon is the anchor that says the item is still the one the block was written for
    rel = "modules/launcher/items/AppItem.qml"
    s = read(rel)
    if "id: favouriteIcon" not in s:
        raise LookupError("favouriteIcon")
    s = append_block(s, own("appitem-block.qml"))
    return {rel: s, **components("services/DockPins.qml")}


def dock():
    # The bar's "dock" entry (shell.json's bar entries): pinned apps and open windows (Dock.qml), each with a
    # Caelestia-style hover popout (DockMenu.qml), shown through the bar's own popout machinery
    bar = read("modules/bar/Bar.qml")
    bar = insert(bar, '        } else if (id === "activeWindow"', '''        } else if (id === "dock") {
            const dock = ch.item;
            const cell = dock.cellAt(mapToItem(dock, 0, y).y);
            if (cell && !dock.dragging) {
                popouts.dockItem = dock;
                popouts.dockTarget = cell.modelData;
                popouts.currentName = "dock";
                // (its last place once the cell is gone, e.g. its window closed: not an error on every update)
                let last = cell.mapToItem(root, 0, cell.height / 2).y;
                popouts.currentCenter = Qt.binding(() => (dock.flick.contentY, last = cell ? cell.mapToItem(root, 0, cell.height / 2).y : last));
                popouts.hasCurrent = true;
            } else {
                popouts.hasCurrent = false;
            }
''')
    bar = insert(bar, '            DelegateChoice {\n                roleValue: "tray"', '''            DelegateChoice {
                roleValue: "dock"
                delegate: EntryWrapper {
                    Layout.fillHeight: true
                    Layout.preferredHeight: 0

                    Dock {
                        screen: root.screen
                        popouts: root.popouts
                    }
                }
            }
''')

    wrapper = insert(read("modules/bar/popouts/Wrapper.qml"), "    property real currentCenter\n",
                     "    property alias dockTarget: popoutState.dockTarget\n    property alias dockItem: popoutState.dockItem\n",
                     before=False)
    state = insert(read("modules/bar/popouts/PopoutState.qml"), "    property bool hasCurrent\n",
                   "    property var dockTarget\n    property var dockItem\n", before=False)
    content = insert(read("modules/bar/popouts/Content.qml"), '        Popout {\n            name: "bluetooth"', '''        Popout {
            name: "dock"
            sourceComponent: DockMenu {
                popouts: root.popouts
            }
        }

''')

    files = {
        "modules/bar/Bar.qml": bar,
        "modules/bar/popouts/Wrapper.qml": wrapper,
        "modules/bar/popouts/PopoutState.qml": state,
        "modules/bar/popouts/Content.qml": content,
    }
    return files | components("modules/bar/components/Dock.qml", "modules/bar/popouts/DockMenu.qml", "services/AgrosHdr.qml",
                              "services/HdrPreview.qml", "services/hdr-preview.frag.qsb", "services/DotsSettings.qml",
                              "services/DockPins.qml")


def window_icons():
    """One lookup for every icon of a window (bar workspaces, active window, dock and its popout; the switcher loads
    the same file): ~/.config/quickshell/common/WindowApps.qml, as Icons.windowApps, getAppIcon and
    getAppCategoryIcon through it"""
    rel = "utils/Icons.qml"
    s = read(rel)
    # (Quickshell's own lookup until the file has loaded)
    s = swap(s, "DesktopEntries.heuristicLookup(name)?.icon",
             "(root.windowApps?.appEntry(name) ?? DesktopEntries.heuristicLookup(name))?.icon", "getAppIcon's lookup")
    s = swap(s, "DesktopEntries.heuristicLookup(name)?.categories",
             "(root.windowApps?.appEntry(name) ?? DesktopEntries.heuristicLookup(name))?.categories",
             "getAppCategoryIcon's lookup")
    s = append_block(s, """
    // ---- caelestia-overlay: a window's app and icon, the switcher's lookup too (../common/WindowApps.qml; not an
    // import: Quickshell blocks those from outside this folder) ----
    readonly property var windowApps: windowAppsFile.item
    property Loader windowAppsFile: Loader {
        source: `file://${Quickshell.shellPath("../common/WindowApps.qml")}`
    }
}
""")
    return {rel: s}


def nexus_region():
    """Nexus > Language & region: the weather location picker (the desktop forecast widget's, ../common/PlacePicker.qml,
    in place of Caelestia's "coming soon"), and the system clock: time, network time (NTP), date and time by hand, time
    zone (timedatectl)"""
    rel = "modules/nexus/pages/LanguageAndRegion.qml"
    s = read(rel)
    s = insert(s, "import Quickshell\n", "import Quickshell.Io\n", before=False)
    # Caelestia's "coming soon" card only (its block, which must still say so), not up to the next section's comment:
    # a section an update puts in between, or that comment gone further down, was cut out with it
    s = swap_block(s, "        // Placeholder until the map-based location picker lands\n", own("nexus-weather-block.qml"),
                   "the weather location placeholder", must="coming soon")
    clock = """            first: true
            last: true
            label: Tr.tr("Clock format")"""
    s = swap(s, clock, clock.replace("            last: true\n", ""), "the clock format row")
    s = insert(s, "            onSelected: item => GlobalConfig.services.clockFormat = item.value\n        }\n",
               own("nexus-time-block.qml"), before=False)
    return {rel: s} | components("modules/nexus/common/SuggestRow.qml")


def dock_space():
    # The dock turned off (or left out by an update): its entry in the bar's list (shell.json) matched nothing and its
    # space went, moving the workspaces down and the tray and clock up. Kept as space instead, so the rest stays put
    bar = read("modules/bar/Bar.qml")
    if 'roleValue: "dock"' in bar:
        return {}
    return {"modules/bar/Bar.qml": insert(bar, '            DelegateChoice {\n                roleValue: "logo"', """            DelegateChoice {
                roleValue: "dock"
                delegate: EntryWrapper {
                    Layout.fillHeight: true
                }
            }
""")}


def bluetooth():
    # Bar Bluetooth popout: the link button only toggled "connected", which fails for a device
    # that was never paired. Pair (and trust) it first, then connect once pairing finishes.
    rel = "modules/bar/popouts/Bluetooth.qml"
    s = read(rel)
    old = "                    onClicked: device.modelData.connected = !device.modelData.connected\n"
    s = swap(s, old, """                    onClicked: {
                        const d = device.modelData;
                        if (d.paired) {
                            d.connected = !d.connected;
                            return;
                        }
                        // caelestia-overlay: new device, pair it first
                        const adapter = Bluetooth.defaultAdapter; // qmllint disable unresolved-type
                        if (adapter)
                            adapter.pairable = true;
                        d.trusted = true;
                        d.pair();
                    }
""", "connect button")
    s = insert(s, "            MaterialIcon {\n                text: Icons.getBluetoothIcon(device.modelData.icon)", """            // caelestia-overlay: connect as soon as a new device finishes pairing
            Connections {
                function onPairedChanged(): void {
                    if (device.modelData.paired && !device.modelData.connected)
                        device.modelData.connected = true;
                }

                target: device.modelData
            }

""")
    return {rel: s}


def spotify_tray():
    # Spotify always marks its tray icon "Passive", which Caelestia hides; show it anyway.
    # Both the icons (Tray.qml) and the popout menus (Content.qml) filter the list: both must match,
    # or hovering one icon opens the next one's menu
    out = {}
    for rel, n in (("modules/bar/components/Tray.qml", 1), ("modules/bar/popouts/Content.qml", 2)):
        s = read(rel)
        if s.count("i.status !== Status.Passive") != n:
            raise LookupError(f"Passive filter in {rel}")
        out[rel] = s.replace("i.status !== Status.Passive", '(i.status !== Status.Passive || i.id === "spotify-client")')
    return out


def favourites_az():
    # Super menu: favourites at the top, then the other apps, each in alphabetical order (Caelestia orders them by
    # how often they're opened)
    rel = "modules/launcher/services/Apps.qml"
    s = read(rel)
    old = "    list: appDb.apps\n"
    return {rel: swap(s, old, """    list: {
        const fav = GlobalConfig.launcher.favouriteApps;
        const isFav = e => Strings.testRegexList(fav, (e.entry ?? e).id);
        const name = e => String((e.entry ?? e).name ?? e.name).toLowerCase();
        const az = (a, b) => name(a).localeCompare(name(b));
        return [...appDb.apps.filter(isFav).sort(az), ...appDb.apps.filter(e => !isFav(e)).sort(az)];
    }
""", old.strip())}


def launcher_by_kind():
    # Super menu: an app is found by what it is too (its launcher entry's generic name and keywords), not only by its
    # name: "term" found nothing, foot's name is Foot (a "Terminal"), nor "files" Thunar. Those found by name first, as
    # before; then the others, as Caelestia's own >g and >k prefixes find them, those whose generic name, then keywords,
    # have a word starting with the text (a plural's "s" aside) first: "term" Micro (a Text Editor, its keyword
    # "terminal") came before Foot (a Terminal), "files" Desktop Settings ("dotfiles") before Thunar (a File Manager)
    rel = "modules/launcher/services/Apps.qml"
    old = """            if (!search.startsWith(`${prefix}t `))
                return query(search).map(e => e.entry);
"""
    return {rel: swap(read(rel), old, """            // caelestia-overlay: then the apps found by what they are (generic name, keywords), after those by name
            if (!search.startsWith(`${prefix}t `)) {
                const byName = query(search).map(e => e.entry);
                const q = ` ${search.trim().toLowerCase().replace(/\\s+/g, " ").replace(/s$/, "")}`;
                const text = t => ` ${String(t ?? "").toLowerCase().replace(/[\\s,;.\\/_-]+/g, " ")}`;
                const word = t => text(t).includes(q);
                const rank = e => word(e.genericName) ? 0 : word(e.keywords) ? 1
                    : text(e.genericName).includes(q.slice(1)) || text(e.keywords).includes(q.slice(1)) ? 2 : 3;
                // (a plain look at each app, not query() with other keys: changing keys rebuilt the whole search index,
                // twice a keystroke. No flatMap: QML's JavaScript has none, and the menu came up empty)
                const found = list.filter(e => !byName.includes(e.entry) && rank(e) < 3);
                const byKind = found.filter(e => rank(e) === 0).concat(found.filter(e => rank(e) === 1),
                    found.filter(e => rank(e) === 2)).map(e => e.entry);
                return byName.concat(byKind);
            }
""", "the Super menu's search by name")}


def tray_menu_fallback():
    # Right-clicking a tray icon with no standard menu (Wine apps: the Epic Games launcher) opens the app's own menu
    # (~/.local/bin/tray-menu: its ContextMenu call, which Quickshell doesn't make); it did nothing
    rel = "modules/bar/components/TrayItem.qml"
    s = read(rel)
    s = insert(s, "import Quickshell.Services.SystemTray\n", "import Quickshell\n")
    s = swap(s, """        else
            modelData.secondaryActivate();""", """        else if (!modelData.hasMenu)
            Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/tray-menu", modelData.id]);
        else
            modelData.secondaryActivate();""", "right-click branch")
    return {rel: s}


def tray_az():
    # Tray icons in alphabetical order (by name, else id). The icons (Tray.qml) and the popout menus (Content.qml)
    # each list them, and must agree, or hovering one icon opens another's menu: all lists get the same order.
    # Builds on the Spotify tray feature's version of the files
    old = "!GlobalConfig.bar.tray.hiddenIcons.includes(i.id))"
    new = old + '.sort((a, b) => (a.title || a.id).localeCompare(b.title || b.id, undefined, { sensitivity: "base" }))'
    out = {}
    for rel, n in (("modules/bar/components/Tray.qml", 1), ("modules/bar/popouts/Content.qml", 2)):
        t = read(rel)
        if t.count(old) != n:
            raise LookupError(f"tray list in {rel}")
        out[rel] = t.replace(old, new)
    return out


def internal_brightness():
    # Brightness slider only on built-in screens: external monitors use their own buttons/menu
    rel = "modules/osd/Content.qml"
    s = read(rel)
    if s.count("Config.osd.enableBrightness") != 2:
        raise LookupError("Config.osd.enableBrightness")
    s = s.replace("Config.osd.enableBrightness", "(Config.osd.enableBrightness && root.builtIn)")
    s = insert(s, "    required property real brightness\n", """    readonly property bool builtIn: /^(eDP|LVDS|DSI)/.test(monitor?.modelData?.name ?? "")
""", before=False)
    # ...nor the popup for an external screen's brightness change (the bar's scroll, its late DDC read): it showed with
    # volume alone. Its level is only the slider's, not shown there
    w = "modules/osd/Wrapper.qml"
    osd = insert(read(w), "        function onBrightnessChanged(): void {\n", """            if (!/^(eDP|LVDS|DSI)/.test(root.screen?.name ?? ""))
                return;
""", before=False)
    return {rel: s, w: osd}


def bar_space_refit():
    # The bar's reserved space changed (its "always shown" setting, a screen left without a bar, the bar dragged out):
    # maximised and snapped windows fitted to the new free part (windows.lua's dots.refit_placed_soon). Hyprland has no
    # event for a layer's reserved space changing in place, as Caelestia's bar does
    rel = "modules/drawers/Exclusions.qml"
    s = read(rel)
    return {rel: swap(s, """        anchors.left: true
        exclusiveZone: root.bar.exclusiveZone
""", """        anchors.left: true
        exclusiveZone: root.bar.exclusiveZone
        onExclusiveZoneChanged: Quickshell.execDetached(["hyprctl", "eval", "dots.refit_placed_soon()"])
""", "the bar's exclusion zone")}


def logo_inert():
    # Bar logo: just the logo, no click (Caelestia's opens the launcher, which Super does already)
    rel = "modules/bar/components/OsIcon.qml"
    s = read(rel)
    old = """    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            const screenState = ShellState.forActive();
            screenState.launcher = !screenState.launcher;
        }
    }

"""
    return {rel: swap(s, old, "", "logo MouseArea")}


def tray_menu_gaps():
    # The tray menu's items take a click in the gaps between them too: each one's click area (its highlight) reached
    # half the padding past its text, the column spaced wider, and a click between two items did nothing
    rel = "modules/bar/popouts/TrayMenu.qml"
    s = swap(read(rel), """                        StateLayer {
                            anchors.margins: -Tokens.padding.extraSmall / 2
                            anchors.leftMargin: -Tokens.padding.small
""", """                        StateLayer {
                            anchors.margins: -Tokens.padding.extraSmall / 2
                            anchors.topMargin: -menu.spacing / 2 // caelestia-overlay: meeting the next item's
                            anchors.bottomMargin: -menu.spacing / 2
                            anchors.leftMargin: -Tokens.padding.small
""", "the tray menu items' click area")
    return {rel: s}


def menus_inside():
    # A menu (the Settings app's choices, any other of Caelestia's) kept inside its window: opened from a button near
    # the window's edge, it ran past it and was cut off there. Moved back in by as much as it's out
    rel = "components/controls/Menu.qml"
    s = swap(read(rel), "            return item.mapToItem(root.parent, off, 0).x + root.marginX;\n",
             "            const at = item.mapToItem(root.parent, off, 0).x + root.marginX;\n"
             "            return root.parent ? Math.max(0, Math.min(at, root.parent.width - width)) : at; // caelestia-overlay: inside the window (once it has one)\n",
             "the menu's place across")
    s = swap(s, "            return item.mapToItem(root.parent, 0, off).y + root.marginY;\n",
             "            const at = item.mapToItem(root.parent, 0, off).y + root.marginY;\n"
             "            return root.parent ? Math.max(0, Math.min(at, root.parent.height - height)) : at; // caelestia-overlay: inside the window (once it has one)\n",
             "the menu's place down")
    return {rel: s}


def steam_installed_only():
    # Steam's tray menu: the recent games at the top only show installed games (not Proton, runtimes,
    # uninstalled games); list from ~/.local/bin/steam-installed-games, refreshed each time the menu opens
    content = read("modules/bar/popouts/Content.qml")
    old = "                        trayItem: trayMenu.modelData.menu"  # (not its qmllint comment, which changes)
    content = swap(content, old, "                        trayId: trayMenu.modelData.id\n" + old, "TrayMenu trayItem")

    rel = "modules/bar/popouts/TrayMenu.qml"
    s = read(rel)
    s = insert(s, "import Quickshell.Widgets\n", "import Quickshell.Io\n", before=False)
    s = insert(s, "    required property QsMenuHandle trayItem\n", """    property string trayId
    // Steam: installed game names (caelestia-overlay)
    property var steamGames: null

    Process {
        running: root.trayId === "steam"
        command: [Quickshell.env("HOME") + "/.local/bin/steam-installed-games"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.steamGames = JSON.parse(text);
                } catch (e) {}
            }
        }
    }

    // Hide entries of Steam's recent-games section (before the first separator) that aren't installed games
    function hideEntry(menu: var, entries: var, index: int): bool {
        if (trayId !== "steam" || !steamGames || menu.isSubMenu)
            return false;
        const sep = entries.findIndex(e => e.isSeparator);
        if (sep < 0 || index > sep)
            return false;
        if (index === sep) // the separator itself: hide it if no game is left above it
            return !entries.slice(0, sep).some(e => steamGames.includes(e.text));
        return !steamGames.includes(entries[index].text);
    }
""", before=False)
    old = """            StyledRect {
                id: item

                required property QsMenuEntry modelData
"""
    s = swap(s, old, old + """                required property int index

                visible: !root.hideEntry(menu, menuOpener.children.values, index)
""", "menu item delegate")
    old = "                implicitHeight: modelData.isSeparator ? 1 : children.implicitHeight\n"
    s = swap(s, old, "                implicitHeight: !visible ? 0 : modelData.isSeparator ? 1 : children.implicitHeight\n", "item implicitHeight")
    return {"modules/bar/popouts/Content.qml": content, rel: s}


def lock_tint():
    # The lock screen's blurred wallpaper dimmed like the login screen's (shell.json: lock.useWallpaper)
    rel = "modules/lock/LockSurface.qml"
    s = read(rel)
    s = insert(s, "    Component {\n        id: screencopyBackground\n", """    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colours.palette.m3surface, 0.45)
        opacity: background.opacity
    }

""")
    return {rel: s}


def windows_restart():
    """The power menu's "Restart into Windows" (Windows' four panes), under Restart, where the boot menu has Windows
    (agros-boot's boot-menu notes its entry in /var/lib/agros/windows-entry, watched): the next boot, that one only, set
    to Windows by agros-windows-reboot.service (polkit lets a user at the machine start it), then the restart as
    Restart's; not set (no Windows Boot Manager, GRUB on Btrfs), said in a notification and no restart. Dual-booters
    reached Windows only with Esc in the boot menu's 1 s"""
    menu = "modules/session/Content.qml"
    m = read(menu)
    m = swap(m, "        KeyNavigation.up: reboot\n    }\n",
             "        KeyNavigation.up: windows.visible ? windows : reboot\n    }\n", "the power menu's Shut down")
    m = swap(m, "        KeyNavigation.up: hibernate\n        KeyNavigation.down: shutdown\n    }\n", """        KeyNavigation.up: hibernate
        KeyNavigation.down: windows.visible ? windows : shutdown
    }

    // caelestia-overlay (windows_restart): Restart into Windows, where the boot menu has it
    SessionButton {
        id: windows

        visible: root.windowsEntry !== ""
        icon: "window"
        command: ["sh", "-c", "systemctl start agros-windows-reboot.service && exec systemctl reboot; notify-send -a AgrOS -i dialog-warning 'Restart into Windows' 'Windows could not be set as the next boot: pick it in the boot menu (Esc as the PC starts).'"]
        updates: root.updateReady

        KeyNavigation.up: reboot
        KeyNavigation.down: shutdown
    }
""", "the power menu's Restart")
    m = insert(m, "    property bool firmwareReady\n", """
    // caelestia-overlay (windows_restart): Windows' entry in the boot menu, as boot-menu notes it ("": none)
    property string windowsEntry

    FileView {
        path: "/var/lib/agros/windows-entry"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.windowsEntry = text().trim()
        onLoadFailed: root.windowsEntry = ""
    }
""", before=False)
    return {menu: m}


def lock_instant_fail():
    # A wrong password on the lock screen said at once, not after about 2 s: nodelay on the pam_unix and pam_faillock
    # lines (each asks for that delay) in the lock's own PAM config (Caelestia's assets/pam.d/passwd, which its
    # PamContext reads from the shell's folder: the login screen, sudo and the TTYs keep theirs). pam_faillock otherwise
    # stays as it is: tries still counted, and too many lock the account out as before
    rel = "assets/pam.d/passwd"
    lines, unix, faillock = read(rel).split("\n"), 0, 0
    for i, line in enumerate(lines):
        words = line.split()
        if words[:1] == ["auth"] and ("pam_unix.so" in words or "pam_faillock.so" in words):
            unix += "pam_unix.so" in words
            faillock += "pam_faillock.so" in words
            if "nodelay" not in words:
                lines[i] = line.rstrip() + " nodelay"
    if unix != 1 or faillock < 1:
        raise LookupError("the lock's pam_unix and pam_faillock lines (assets/pam.d/passwd)")
    return {rel: "\n".join(lines)}


def lock_cursor():
    # A blinking text cursor after the lock screen's password characters (before the placeholder when empty)
    rel = "modules/lock/center/InputField.qml"
    s = read(rel)
    # Room for the cursor left of the placeholder: the field is only as wide as the placeholder, and clips
    old = "    readonly property alias placeholderWidth: nonAnimPlaceholder.width\n"
    s = swap(s, old, "    readonly property real cursorGap: 2 + Tokens.spacing.small\n"
                       "    readonly property real placeholderWidth: nonAnimPlaceholder.width + cursorGap\n", "placeholderWidth")
    s = insert(s, "        anchors.verticalCenterOffset: 1\n\n        text: nonAnimPlaceholder.text\n",
               "        anchors.horizontalCenterOffset: root.cursorGap / 2\n")
    s = insert(s, "    component CharItem: Item {\n", """    Rectangle {
        id: textCursor

        x: root.buffer ? charList.x + charList.width - charList.implicitHeight / 2 + Tokens.spacing.extraSmall
                       : placeholder.x - width - Tokens.spacing.small
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: 2
        implicitHeight: charList.implicitHeight * 1.6
        radius: 1
        color: Colours.palette.m3primary
        visible: !root.pam.passwd.active && root.pam.state !== Pam.MaxTries

        // Solid while typing, then blinks, for 10 s after the last key (then solid till the next): blinking for good, a
        // locked screen still on redrew its window for every blink (as cursor_blink_rest does for text fields)
        Connections {
            function onBufferChanged(): void {
                blink.restart();
                blinking.restart();
            }

            target: root.pam
        }

        Timer {
            id: blinking

            running: true
            interval: 10000
            onTriggered: textCursor.opacity = 1
        }

        // (and again as its screen gets the keyboard: after waking, the sign that typing goes in)
        Window.onActiveChanged: {
            if (Window.active) {
                blink.restart();
                blinking.restart();
            }
        }

        SequentialAnimation on opacity {
            id: blink

            running: textCursor.visible && blinking.running // (not while it checks the password, nor after too many tries)
            loops: Animation.Infinite
            NumberAnimation { to: 1; duration: 0 }
            PauseAnimation { duration: 530 }
            NumberAnimation { to: 0; duration: 120 }
            PauseAnimation { duration: 410 }
        }
    }

""")
    return {rel: s}


def scroll_lock():
    # A Scroll Lock icon with Caps and Num Lock at the bottom of the bar (state: ScrollLock.qml)
    # (the overlay's LockStatus.qml replaces Caelestia's whole: only over the one it was made from, LOCKSTATUS_FROM,
    # so a release that changes it (a fix, a property StatusIcons sets) skips this, not loses that change silently)
    icons = read("modules/bar/components/status/LockStatus.qml")
    now = hashlib.sha256(icons.encode()).hexdigest()
    if now not in LOCKSTATUS_FROM:
        raise LookupError(f"LockStatus.qml changed since the overlay's was made from it (now {now})")
    status = read("modules/bar/components/StatusIcons.qml")
    old = "            return !Hypr.capsLock && !Hypr.numLock;\n"
    status = swap(status, old, "            return !Hypr.capsLock && !Hypr.numLock && !ScrollLock.on;\n", "lockStatus collapsed")
    popout = read("modules/bar/popouts/LockStatus.qml")
    popout = insert(popout, """        text: Hypr.numLock ? Tr.tr("Num lock enabled") : Tr.tr("Num lock disabled")\n    }\n""", """
    StyledText {
        text: ScrollLock.on ? "Scroll lock enabled" : "Scroll lock disabled"
    }
""", before=False)
    files = {"modules/bar/components/StatusIcons.qml": status, "modules/bar/popouts/LockStatus.qml": popout}
    files |= components("services/ScrollLock.qml")
    files["modules/bar/components/status/LockStatus.qml"] = own("LockStatus.qml")
    return files


def updates_button():
    # Super menu: a "check for updates" button right of the search bar (~/.local/bin/update-apps --check-now). Its
    # icon spins while checking (closed and opened again meanwhile too); then a notification says the result, and
    # clicking it opens Settings' Updates
    rel = "modules/launcher/Content.qml"
    t = read(rel)
    t = insert(t, "import QtQuick\n", "import Quickshell\nimport Quickshell.Io\n", before=False)
    old = """        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.padding
"""
    t = swap(t, old, """        anchors.left: parent.left
        anchors.right: updatesButton.left
        anchors.bottom: parent.bottom
        anchors.margins: root.padding
        anchors.rightMargin: Tokens.spacing.small
""", "search bar anchors")
    t = insert(t, "    SearchBar {\n", """    // caelestia-overlay: check for updates; the icon spins until the check is done
    IconButton {
        id: updatesButton

        anchors.right: parent.right
        anchors.rightMargin: root.padding
        anchors.verticalCenter: search.verticalCenter
        implicitWidth: search.implicitHeight
        implicitHeight: search.implicitHeight
        // Just the icon, in the accent colour (a highlight on hover, no background)
        type: IconButton.Text
        inactiveOnColour: Colours.palette.m3primary
        icon: "sync"
        // (the check itself in AgrosUpdateCheck, which outlives the menu: reopened while it runs, still spinning)
        onClicked: AgrosUpdateCheck.start()

        RotationAnimation {
            target: updatesButton.label
            property: "rotation"
            running: AgrosUpdateCheck.running
            from: 360
            to: 0
            duration: 1000
            loops: Animation.Infinite
            onStopped: updatesButton.label.rotation = 0
        }
    }

""")
    return {rel: t, **components("services/AgrosUpdateCheck.qml")}


def settings_button():
    # Super menu: a settings button left of the updates one (updates_button), opening the settings (Caelestia's Nexus,
    # with AgrOS's pages); the menu closes as it opens
    rel = "modules/launcher/Content.qml"
    t = read(rel)
    t = insert(t, "import QtQuick\n", "import qs.modules.nexus\n", before=False)
    t = swap(t, "        anchors.right: updatesButton.left\n", "        anchors.right: settingsButton.left\n", "search bar anchors")
    t = insert(t, "    // caelestia-overlay: check for updates; the icon spins until the check is done\n", """    // caelestia-overlay: the settings (Nexus)
    IconButton {
        id: settingsButton

        anchors.right: updatesButton.left
        anchors.verticalCenter: search.verticalCenter
        implicitWidth: search.implicitHeight
        implicitHeight: search.implicitHeight
        // Just the icon, in the accent colour, as the updates button
        type: IconButton.Text
        inactiveOnColour: Colours.palette.m3primary
        icon: "settings"
        onClicked: {
            root.screenState.launcher = false;
            WindowFactory.create(null, {});
        }
    }

""")
    return {rel: t}


def nexus_pages():
    # AgrOS's settings in Caelestia's own settings (Nexus), its pages there among Nexus's own in their categories: the
    # page it opens on (AgrosHome.qml), Display (AgrosDisplay.qml: Nexus's own is a TODO), Updates (AgrosUpdates.qml, in
    # Nexus's placeholder), and dots-settings's pages (AgrosPage.qml); what's left of dots-settings's other pages (what
    # Nexus doesn't show itself) under Nexus's Wallpaper & style, Panels and Services (AgrosSections.qml). Nexus's two
    # lists (the pages, and the component for each) go by position: each one goes into both at the same place, and the
    # bar's popout, which opens Nexus at a page by its position, is told where its pages went
    def entry(label, icon, desc, cat):
        return f"""        {{
            label: "{label}", // caelestia-overlay: AgrOS's
            icon: "{icon}",
            description: "{desc}",
            category: "{cat}"
        }},
"""

    def comp(label, page):
        body = page if page.endswith("}") else f"""AgrosPage {{
                title: "{label}"
                pageId: "{page}"
            }}"""
        return f"""        Component {{
            // {label} (caelestia-overlay: AgrOS's)
            {body}
        }},
"""

    # (start; start of Connectivity; end of Connectivity; end of System; start of Shell)
    places = [("        // Appearance\n", True, [("Home", "home", "The settings most looked for", "home", "AgrosHome {}")]),
              ("        // Connectivity\n", False, [("Display", "monitor", "Screens, their arrangement, night light", "connectivity", "AgrosDisplay {}")]),
              ("        // System\n", True, [("Mouse & keyboard", "mouse", "Pointer, touchpad, keyboard layout", "connectivity", "input")]),
              ("        // Shell\n", True, [("Power & sleep", "bedtime", "Screen off, sleep and power off times", "system", "power"),
                                          ("Features", "auto_awesome", "Games, Lutris, the shell's extras", "system", "features"),
                                          ("AgrOS", "handyman", "Check my system, your accounts, hardware apps", "system", "AgrosTools {}"),
                                          ("Manual", "menu_book", "How AgrOS works", "system", "AgrosManual {}"),
                                          ("Startup", "rocket_launch", "Apps started at login", "system", "startup"),
                                          ("People", "group", "The accounts on this PC, administrators", "system", "users"),
                                          # (Caelestia's options no other page has: the old Settings app's "All Caelestia
                                          # options", less the ones shown elsewhere)
                                          ("Advanced", "tune", "Every other option of the shell's", "system", """AgrosPage {
                title: "Advanced"
                pageId: "caelestia"
                advanced: true
            }""")]),
              ("        // Shell\n", False, [("Windows", "select_window", "Floating or tiling, focus, title bars", "shell", "windows"),
                                           ("Shortcuts", "keyboard", "Keyboard shortcuts", "shell", "keys")])]
    reg, comps = read("modules/nexus/PageRegistry.qml"), read("modules/nexus/PageCompRegistry.qml")
    for anchor, before, pages in places:
        reg = insert(reg, anchor, "".join(entry(l, i, d, c) for l, i, d, c, _ in pages), before=before)
        comps = insert(comps, anchor, "".join(comp(l, page) for l, _, _, _, page in pages), before=before)
    # Updates: Nexus's placeholder (the first under System, Plugins' the second)
    comps = swap(comps, """        // System
        Component {
            PlaceholderComp {}
        },
""", """        // System
        Component {
            // Updates (caelestia-overlay: AgrOS's)
            AgrosUpdates {}
        },
""", "updates placeholder")

    # The pages in AgrOS's order, under its titles (the nav list's groups), each with the dots-settings pages whose
    # settings its search finds it by (agros). Reordered in both lists alike; Nexus's own pages not named here (a new
    # one in an update) go at the end of System
    order = [("home", "", ["home"]),
             ("look", "Look & feel", ["palette", "select_window", "dock_to_bottom"]),
             ("devices", "Devices", ["monitor", "volume_up", "mouse", "devices_other", "wifi"]),
             ("apps", "Apps & shortcuts", ["apps", "rocket_launch", "keyboard"]),
             ("system", "System", ["update", "bedtime", "handyman", "auto_awesome", "build", "globe", "group", "tune", "menu_book", "info"])]
    # (Nexus's Plugins page: a placeholder, nothing on it yet: left out until Caelestia fills it)
    drop = {"extension"}
    agros = {"palette": ["look", "panels"], "dock_to_bottom": ["panels", "bar", "launcher", "session"], "build": ["notifs", "region"],
             "monitor": ["screens"], "mouse": ["input"], "auto_awesome": ["features"], "rocket_launch": ["startup"],
             "select_window": ["windows"], "keyboard": ["keys"], "apps": ["defaults"], "tune": ["caelestia"], "group": ["users"], "bedtime": ["power"]}

    def items(text, head):
        """The list at head ("readonly property list<var> pages: ["): where its items start and end, and each item
        (its lines, from its opening line to its "}," at the list's indent), comments between them dropped"""
        start = text.index(head) + len(head)
        end = text.index("\n    ]\n", start) + 1
        out, cur = [], []
        for line in text[start:end].splitlines(keepends=True):
            if not cur and line.startswith("        ") and line.rstrip().endswith("{") and not line.startswith("         "):
                cur = [line]
            elif cur:
                # (the last one may have no comma)
                if line in ("        },\n", "        }\n"):
                    cur.append("        },\n")
                    out.append("".join(cur))
                    cur = []
                else:
                    cur.append(line)
        if cur or not out:
            raise LookupError(f"the list {head.strip()}")
        return start, end, out

    rs, re_, pages = items(reg, "    readonly property list<var> pages: [\n")
    cs, ce, pcomps = items(comps, "    readonly property list<Component> pageComps: [\n")
    if len(pages) != len(pcomps):
        raise LookupError("Nexus's page lists out of step")
    icons = [re.search(r'^ {12}icon: "([^"]+)"', p, re.M).group(1) for p in pages]
    rank = {icon: (i, j, cat) for i, (cat, _, ics) in enumerate(order) for j, icon in enumerate(ics)}
    placed = sorted((k for k in range(len(pages)) if icons[k] not in drop), key=lambda k: rank.get(icons[k], (len(order) - 1, 99, "system"))[:2])
    new_pages = []
    for k in placed:
        page = re.sub(r'^( {12}category: )"[^"]*"', f'\\1"{rank.get(icons[k], (0, 0, "system"))[2]}"', pages[k], flags=re.M)
        page = re.sub(r'^( {12}icon: "[^"]+",\n)', lambda m: m.group(1) + f"            agros: {json.dumps(agros.get(icons[k], []))},\n", page, flags=re.M)
        new_pages.append(page)
    reg = reg[:rs] + "".join(new_pages) + reg[re_:]
    comps = comps[:cs] + "".join(pcomps[k] for k in placed) + comps[ce:]
    reg = insert(reg, "    readonly property list<var> pages: [\n", f"""    // caelestia-overlay: the titles over the nav list's groups (AgrOS's, by category)
    readonly property var titles: {json.dumps({cat: title for cat, title, _ in order if title})}
""")

    # The bar's popout opens Nexus at these pages: by their icon, as they've moved
    wrapper = swap(read("modules/bar/popouts/Wrapper.qml"), """["appearance", "network", "bluetooth", "audio"].indexOf(root.queuedMode)""",
                   """PageRegistry.pages.findIndex(p => p.icon === ({ appearance: "palette", network: "wifi", bluetooth: "devices_other", audio: "volume_up" })[root.queuedMode]) // caelestia-overlay: by icon (AgrOS moved them)""",
                   "popout's nexus pages")

    # The nav list: a title over each group; the search over it (Nexus's did nothing) keeps the pages whose name, what
    # they're about, or one of AgrOS's settings on them has what's typed
    state = insert(read("modules/nexus/NexusState.qml"), "    property bool searchOpen\n", """    property string searchText // caelestia-overlay: the nav search's
    signal clearSearch // caelestia-overlay: a search result's page opened (AgrosSearch.qml)
""", before=False)
    pane = insert(read("modules/nexus/NavPane.qml"), """            value: searchField.text.length > 0
        }
""", """
        // caelestia-overlay: what's searched (the nav list keeps the pages it finds; AgrOS's settings found, in the page's
        // place: AgrosSearch.qml), and cleared when one's page is opened from there
        Binding {
            target: root.nState
            property: "searchText"
            value: searchField.text
        }

        Connections {
            function onClearSearch(): void {
                searchField.text = "";
            }

            target: root.nState
        }
""", before=False)
    nav = read("modules/nexus/navpane/NavLocations.qml")
    nav = swap(nav, """    required property NexusState nState
""", """    required property NexusState nState
    // caelestia-overlay: which pages the search finds (all of them without one)
    readonly property var shown: PageRegistry.pages.map(p => AgrosSettings.matches(p, nState.searchText))
""", "nav shown")
    nav = swap(nav, """                readonly property bool isCategoryStart: index === 0 || PageRegistry.pages[index - 1].category !== modelData.category
                readonly property bool isCategoryEnd: index === list.model.length - 1 || PageRegistry.pages[index + 1].category !== modelData.category
""", """                // caelestia-overlay: its group's first and last of those shown, rounded there while searching too
                readonly property bool isCategoryStart: !PageRegistry.pages.some((p, j) => j < index && root.shown[j] && p.category === modelData.category)
                readonly property bool isCategoryEnd: !PageRegistry.pages.some((p, j) => j > index && root.shown[j] && p.category === modelData.category)
""", "nav item group ends")
    nav = swap(nav, """                readonly property bool isCurrentPage: index === root.nState.currentPageIdx
""", """                readonly property bool isCurrentPage: index === root.nState.currentPageIdx
                // caelestia-overlay: found by the search; the title over its group (none while searching)
                readonly property bool found: root.shown[index] ?? true
                readonly property string groupTitle: isCategoryStart && !root.nState.searchOpen ? PageRegistry.titles[modelData.category] ?? "" : ""
""", "nav item state")
    nav = swap(nav, """                Layout.topMargin: index !== 0 && isCategoryStart ? Tokens.spacing.medium : 0
""", """                Layout.topMargin: (index !== root.shown.indexOf(true) && isCategoryStart ? Tokens.spacing.medium : 0) + (groupTitle ? groupLabel.implicitHeight + Tokens.spacing.small : 0)
                visible: found
""", "nav item margin")
    nav = swap(nav, """                StateLayer {
                    id: stateLayer
""", """                // caelestia-overlay: its group's title, over it
                StyledText {
                    id: groupLabel

                    visible: item.groupTitle !== ""
                    x: Tokens.padding.large
                    y: -implicitHeight - Tokens.spacing.small
                    text: item.groupTitle
                    color: Colours.palette.m3primary
                    font: Tokens.font.label.large
                }

                StateLayer {
                    id: stateLayer
""", "nav item title")

    # Nexus: the shortcut recorder over it; closed, the changes that wait for it applied (the shell's restart)
    nexus = read("modules/nexus/Nexus.qml")
    nexus = insert(nexus, "import qs.modules.nexus\n", "import qs.modules.nexus.common\n", before=False)
    nexus = insert(nexus, "import QtQuick\n", "import QtQuick.Layouts\n", before=False)
    nexus = insert(nexus, "    signal close\n", """    // caelestia-overlay: AgrOS's changes waiting for Nexus to close (the shell's restart), applied now. Opened again
    // before a change still saving at the last close was in: that close's restart left for this one's (it ended this).
    // (Its own object: Nexus has an onCompleted of its own, and two are a load error)
    Component.onDestruction: AgrosSettings.flush()
    QtObject {
        Component.onCompleted: AgrosSettings.flushWanted = false
    }

""", before=False)
    # (what the search finds of AgrOS's settings, in the page's place while something's typed; and AgrOS's settings read
    # again every few seconds while Nexus is open, so one changed elsewhere shows as it is)
    nexus = insert(nexus, "    Pages {\n", """    // caelestia-overlay: AgrOS's settings the search finds, in the page's place (AgrosSearch.qml)
    AgrosSearch {
        id: agrosSearch

        anchors.fill: agrosPages
        visible: nState.searchText.trim().length >= 2
        nState: nState
    }

    // caelestia-overlay: AgrOS's settings read again while open: one changed elsewhere shows as it is
    Timer {
        running: true
        repeat: true
        interval: 4000
        onTriggered: AgrosSettings.refresh()
    }

""")
    nexus = insert(nexus, "    Pages {\n", """        id: agrosPages // caelestia-overlay

        visible: !agrosSearch.visible
""", before=False)
    # (on every page, Home's and Caelestia's own too: why the last change failed; a change that restarts the shell, held
    # until Nexus closes, or now, Nexus opened again at the same page once it's back; a screen's new mode, scale or
    # orientation, kept or put back, which it is by itself when the seconds shown run out)
    nexus = insert(nexus, "    NavPane {\n", """    // caelestia-overlay: the last change that failed; the shell's restart waiting for Nexus to close; a screen's change
    // to keep (AgrosSettings.qml)
    StyledRect {
        id: agrosBanner

        readonly property bool confirm: AgrosSettings.confirmLeft > 0

        anchors.horizontalCenter: agrosPages.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.padding.extraLarge
        z: 5
        visible: confirm || AgrosSettings.error !== "" || AgrosSettings.restartHeld
        width: Math.min(agrosPages.width, held.implicitWidth + Tokens.padding.medium + Tokens.padding.largeIncreased)
        implicitHeight: held.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.full
        color: AgrosSettings.error && !confirm ? Colours.palette.m3errorContainer : Colours.palette.m3secondaryContainer

        RowLayout {
            id: held

            anchors.fill: parent
            anchors.margins: Tokens.padding.small
            anchors.leftMargin: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: agrosBanner.confirm ? "desktop_windows" : AgrosSettings.error ? "error" : "restart_alt"
                color: AgrosSettings.error && !agrosBanner.confirm ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSecondaryContainer
            }

            StyledText {
                Layout.fillWidth: true
                text: agrosBanner.confirm ? "Keep these display settings?" : AgrosSettings.error || "The shell restarts to apply this when you close Settings"
                color: AgrosSettings.error && !agrosBanner.confirm ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSecondaryContainer
                font: Tokens.font.body.small
                wrapMode: Text.Wrap
            }

            TextButton {
                visible: agrosBanner.confirm
                type: ButtonBase.Tonal
                text: "Keep"
                onClicked: AgrosSettings.keepScreens()
            }

            TextButton {
                visible: agrosBanner.confirm
                type: ButtonBase.Text
                text: `Revert (${AgrosSettings.confirmLeft})`
                onClicked: AgrosSettings.revertScreens()
            }

            TextButton {
                visible: !agrosBanner.confirm && !AgrosSettings.error && AgrosSettings.restartHeld
                type: ButtonBase.Tonal
                text: "Restart now"
                onClicked: {
                    AgrosSettings.reopenAt = PageRegistry.pages[nState.currentPageIdx]?.icon ?? "";
                    root.close();
                }
            }
        }
    }

    // caelestia-overlay: recording a shortcut (AgrOS's Shortcuts)
    AgrosKeyCapture {
        anchors.fill: parent
        z: 10
    }

    // caelestia-overlay: a screen's HDR calibrated, on the whole of that screen (a window of its own, over everything)
    AgrosHdrCalibrate {}

""")

    # What's left of dots-settings's pages, at the end of Nexus's own (their content: the page's one ColumnLayout)
    def fold(page, sections):
        t = read(page)
        i = t.rstrip().rfind("\n    }\n}")
        if i < 0 or "AgrosSections" in t:
            raise LookupError(f"{page}: its end")
        return t[:i + 1] + f"""
        // caelestia-overlay: AgrOS's settings Nexus doesn't show itself
        AgrosSections {{
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.large
            firstHeader: false
{sections}        }}
""" + t[i + 1:]

    # The bar's edge (AgrOS's: bar_side) first on Nexus's Taskbar page, where the bar's settings are, not at the end of
    # Panels' AgrOS sections; there still if that page has changed
    tb = "modules/nexus/pages/panels/TaskbarPanel.qml"
    try:
        taskbar = swap(read(tb), """        // Behaviour
        SectionHeader {
            first: true
""", """        // caelestia-overlay: which edge it's on (AgrOS's setting: the shell restarts with it there)
        SectionHeader {
            first: true
            text: "Position"
        }

        AgrosRow {
            first: true
            last: true
            key: "bar.side"
        }

        // Behaviour
        SectionHeader {
""", "the taskbar page's first section")
        # ...and the dock among its components, after the clock: its page (AgrosBarDock.qml) the sub-page after the
        # clock's (Panels' stack: its pages, then the bar's components; the clock's 10 up to 2.5.0, 11 from 2.6.0)
        clock = re.search(r"onClicked: root\.nState\.openSubPage\((\d+)\)\n        \}\n", taskbar[taskbar.find('text: Tr.tr("Clock")'):])
        n = clock.group(1) if clock and 'text: Tr.tr("Clock")' in taskbar else "10"
        taskbar = swap(taskbar, f"""        NavRow {{
            last: true
            icon: "schedule"
            text: Tr.tr("Clock")
            subtext: Tr.tr("Date, icon, background")
            onClicked: root.nState.openSubPage({n})
        }}
""", f"""        NavRow {{
            icon: "schedule"
            text: Tr.tr("Clock")
            subtext: Tr.tr("Date, icon, background")
            onClicked: root.nState.openSubPage({n})
        }}

        // caelestia-overlay: AgrOS's dock
        NavRow {{
            last: true
            icon: "apps"
            text: "Dock"
            subtext: "Pinned apps and open windows"
            onClicked: root.nState.openSubPage({int(n) + 1})
        }}
""", "the taskbar page's clock row")
        comps = swap(comps, """                Component {
                    BarClock {}
                }
""", """                Component {
                    BarClock {}
                }
                Component {
                    AgrosBarDock {}
                }
""", "the clock's sub-page")
    except LookupError:
        taskbar = None
    folded = {
        "modules/nexus/pages/WallpaperAndStyle.qml": fold("modules/nexus/pages/WallpaperAndStyle.qml", """            pageIds: ["look", "panels"]
            onlyGroups: ["Fonts (the shell's)", "Windows", "Shell", "Desktop"]
"""),
        "modules/nexus/pages/PanelsPage.qml": fold("modules/nexus/pages/PanelsPage.qml", """            pageIds: ["panels", "bar", "launcher", "session"]
            skipGroups: ["Desktop"]
""" + ("""            skipKeys: ["bar.side"]
""" if taskbar else "")),
        "modules/nexus/pages/ServicesPage.qml": fold("modules/nexus/pages/ServicesPage.qml", """            pageIds: ["notifs", "region"]
"""),
    }
    # Wallpaper & style: those screens in the place of its one preview, with more than one screen
    style = folded["modules/nexus/pages/WallpaperAndStyle.qml"]
    # (the preview by its id, whatever it is: StyledClippingRect, on Caelestia's main a ClipRect; left as it is if gone)
    head = re.search(r"\n        ([A-Za-z.]+) \{\n            id: wallWrapper\n", style)
    if head:
        style = style.replace(head.group(0), f"""
        // caelestia-overlay: the screens, each with its wallpaper (AgrosScreenWalls.qml), with more than one; the
        // preview with one
        AgrosScreenWalls {{
            id: screenWalls

            Layout.fillWidth: true
        }}

        {head.group(1)} {{
            id: wallWrapper

            visible: !screenWalls.visible
""", 1)
    # The dark theme switch as Settings' light, dark or AMOLED black (AgrOS's, amoled); at the end of the page's AgrOS
    # sections if that's moved
    dark = """        ToggleRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing

            last: true
            text: Tr.tr("Dark theme")
            checked: !Colours.light
            onToggled: Colours.setMode(checked ? "dark" : "light")
        }
"""
    if style.count(dark) == 1:
        style = style.replace(dark, """        // caelestia-overlay: light, dark or AgrOS's AMOLED black, Settings' (look.mode)
        AgrosRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing
            last: true
            key: "look.mode"
        }
""")
    folded["modules/nexus/pages/WallpaperAndStyle.qml"] = style
    # Apps: the desktop's default apps (dots-settings' "defaults" page: mimeapps.list, what xdg-open and the file manager
    # open things with) after Caelestia's own, which only set what the shell opens; before its Library, else at the
    # page's end; left out if neither is there
    apps_page = "modules/nexus/pages/AppsPage.qml"
    defaults = """        // caelestia-overlay: the desktop's default apps (AgrOS's)
        AgrosSections {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.large
            firstHeader: false
            pageIds: ["defaults"]
        }

"""
    try:
        folded[apps_page] = swap_one_of(read(apps_page), ["        // Library\n        SectionHeader {\n",
                                                          "    }\n\n    component DefaultRow: PopupRow {\n"],
                                        lambda old: (defaults + old) if old.startswith("        //") else
                                        "\n" + defaults.rstrip("\n") + "\n" + old, "the Apps page's Library")
    except (LookupError, OSError):
        pass
    # Wallpapers: the screens first, as arranged, each with its wallpaper, one clicked to give it its own
    # (AgrosScreenWalls.qml); at the page's end if its buttons have moved
    walls = read("modules/nexus/pages/wallandstyle/WallpaperSelect.qml")
    screens = """        // caelestia-overlay: the screens, each with its wallpaper (AgrosScreenWalls.qml)
        AgrosScreenWalls {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.large
        }

"""
    if walls.count("        ButtonRow {\n") == 1:
        walls = insert(walls, "        ButtonRow {\n", screens)
    else:
        end = walls.rstrip().rfind("\n    }\n}")
        if end < 0:
            raise LookupError("WallpaperSelect.qml: its end")
        walls = walls[:end + 1] + "\n" + screens + walls[end + 1:]
    folded["modules/nexus/pages/wallandstyle/WallpaperSelect.qml"] = walls

    # Wallpaper & style's Colours: Nexus's is a "page under construction"; AgrOS's colour settings there (the scheme,
    # light or dark, its variant, colours from the wallpaper). One Caelestia has made itself is left as it is
    colours = read("modules/nexus/pages/wallandstyle/ColourSelect.qml")
    if "Page under construction" in colours:
        folded["modules/nexus/pages/wallandstyle/ColourSelect.qml"] = """// caelestia-overlay: AgrOS's colour settings (dots-settings's look page's Colours), Nexus's page being a placeholder
import QtQuick
import QtQuick.Layouts
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Colors")
    isSubPage: true

    AgrosSections {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        pageIds: ["look"]
        onlyGroups: ["Colors"]
    }
}
"""

    files = components("services/AgrosSettings.qml", "modules/nexus/common/AgrosRow.qml",
                       "modules/nexus/common/AgrosSections.qml", "modules/nexus/common/AgrosKeyCapture.qml",
                       "modules/nexus/common/AgrosHdrCalibrate.qml",
                       "modules/nexus/common/AgrosSkeleton.qml", "modules/nexus/common/AgrosScreenWalls.qml",
                       "modules/nexus/common/AgrosSearch.qml",
                       "modules/nexus/pages/AgrosPage.qml", "modules/nexus/pages/AgrosHome.qml",
                       "modules/nexus/pages/AgrosDisplay.qml", "modules/nexus/pages/AgrosUpdates.qml",
                       "modules/nexus/pages/AgrosTools.qml", "modules/nexus/pages/AgrosManual.qml",
                       *(["modules/nexus/pages/AgrosBarDock.qml"] if taskbar else []))
    # Caelestia's options Nexus's own pages set (GlobalConfig.bar.persistent...), by their path: not shown again
    covered = set()
    for dirpath, _, names in os.walk(os.path.join(src, "modules/nexus")):
        for name in names:
            if name.endswith(".qml"):
                with open(os.path.join(dirpath, name), encoding="utf-8") as f:
                    covered |= set(re.findall(r"\b(?:GlobalConfig|Config)\.([a-zA-Z]+(?:\.[a-zA-Z]+)+)", f.read()))
    sections = "modules/nexus/common/AgrosSections.qml"
    files[sections] = swap(files[sections], "    readonly property var covered: []\n",
                           f"    readonly property var covered: {json.dumps(sorted(covered))}\n", "covered options")
    return {"modules/nexus/PageRegistry.qml": reg, "modules/nexus/PageCompRegistry.qml": comps,
            "modules/bar/popouts/Wrapper.qml": wrapper, "modules/nexus/Nexus.qml": nexus,
            "modules/nexus/NexusState.qml": state, "modules/nexus/NavPane.qml": pane,
            "modules/nexus/navpane/NavLocations.qml": nav, **folded, **files, **({tb: taskbar} if taskbar else {})}


def nexus_snappy():
    # Settings (Nexus) quicker and wider: a page's change and a sub-page's in a step quicker each (Caelestia's slowest
    # fades, waited for one after the other, made each click feel late); the pages as wide as the window allows, less
    # a margin, where Nexus kept them a column with the rest empty (maximised, most of the window); its wallpapers'
    # pictures read once at about their size (a new size on every change of width read each one again)
    def quicker(t):
        return (t.replace("Anim.DefaultEffects", "Anim.FastEffects").replace("Anim.SlowEffects", "Anim.DefaultEffects")
                .replace("durations.expressiveDefaultEffects", "durations.expressiveFastEffects"))

    pages, stack = read("modules/nexus/Pages.qml"), read("modules/nexus/common/StackPage.qml")
    if "Anim.SlowEffects" not in pages or "Anim.SlowEffects" not in stack:
        raise LookupError("page transitions")
    # A page's skeleton (AgrosSkeleton.qml) the moment it's chosen, the page made a frame later (made at once, the
    # window showed nothing, and took no clicks, until it was done)
    pages = insert(pages, "import qs.modules.nexus\n", "import qs.modules.nexus.common\n", before=False)
    pages = swap(pages, """    function loadPage(idx: int): void {
        if (currentItem)
            currentItem.destroy();

""", """    // caelestia-overlay: the skeleton first, drawn, then the page made
    property int pendingIdx: -1

    function loadPage(idx: int): void {
        // (the page there, or being made, not made again: Nexus opened at a page asked for it twice, the second
        // copy without what the first had been handed: settings_open_at)
        if (idx === pendingIdx)
            return;
        if (currentItem)
            currentItem.destroy();
        currentItem = null;
        pendingIdx = idx;
        buildTimer.restart();
    }

    function buildPage(idx: int): void {
""", "page loading")
    # (the page out of sight until it's whole, made bit by bit, the skeleton showing meanwhile)
    pages = swap(pages, """        const incubator = comp.incubateObject(container, {
            nState
        });

        const attach = () => {
            incubator.object.anchors.fill = container;
""", """        const incubator = comp.incubateObject(container, {
            nState,
            visible: false
        });

        const attach = () => {
            // (another page chosen while this one was being made: not shown under it)
            if (idx !== pendingIdx)
                return incubator.object.destroy();
            incubator.object.anchors.fill = container;
            incubator.object.visible = true;
""", "page made out of sight")
    pages = insert(pages, "        Component.onCompleted: root.loadPage(root.nState.currentPageIdx)\n", """
        // caelestia-overlay: the page's skeleton until it's made
        AgrosSkeleton {
            anchors.fill: parent
            visible: !root.currentItem
        }
""", before=False)
    pages = insert(pages, "    SequentialAnimation {\n        id: switchAnim\n", """    Timer {
        id: buildTimer

        interval: 16 // (a frame: the skeleton drawn first)
        onTriggered: root.buildPage(root.pendingIdx)
    }

""")
    base = swap(read("modules/nexus/common/PageBase.qml"),
                "    readonly property int cappedWidth: Math.min(Tokens.sizes.nexus.maxContentWidth, width)\n",
                "    readonly property int cappedWidth: Math.min(width, Math.max(Tokens.sizes.nexus.maxContentWidth, Math.round(width * 0.92))) // caelestia-overlay: wider in a wide window\n",
                "page width")
    # (Caelestia's main sizes them otherwise already: left as it is there)
    wall = read("modules/nexus/common/WallItem.qml")
    old_size = """                sourceSize: {
                    const dpr = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1;
                    return Qt.size(width * dpr, height * dpr);
                }
                retainWhileLoading: true
"""
    wall = wall if old_size not in wall else swap(wall, """                sourceSize: {
                    const dpr = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1;
                    return Qt.size(width * dpr, height * dpr);
                }
                retainWhileLoading: true
""", """                // caelestia-overlay: in steps of 256 px (each new size read the picture again)
                sourceSize: {
                    const dpr = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1;
                    return Qt.size(Math.ceil(width * dpr / 256) * 256, Math.ceil(height * dpr / 256) * 256);
                }
                retainWhileLoading: true
""", "wallpaper picture size")
    # The wallpaper's preview no taller than 360 (with the page as wide as the window, it took half of it); as many
    # wallpapers in a row as fit at about 260 each (Nexus's own count at the least)
    style = swap(read("modules/nexus/pages/WallpaperAndStyle.qml"),
                 "                return Math.min(Math.round(cWidth * 0.4), cWidth / screen.width * screen.height);\n",
                 "                return Math.min(Math.round(cWidth * 0.4), cWidth / screen.width * screen.height, 360); // caelestia-overlay: no taller than 360\n",
                 "wallpaper preview size")
    grids = {}
    for rel in ("modules/nexus/pages/wallandstyle/WallpaperSelect.qml", "modules/nexus/pages/wallandstyle/WallpaperCategory.qml"):
        grids[rel] = swap(read(rel), "columns: Config.nexus.wallpapersPerRow\n",
                          "columns: Math.max(Config.nexus.wallpapersPerRow, Math.floor(width / 260)) // caelestia-overlay: as many as fit\n",
                          "wallpapers per row")
    return {"modules/nexus/Pages.qml": quicker(pages), "modules/nexus/common/StackPage.qml": quicker(stack),
            "modules/nexus/common/PageBase.qml": base, "modules/nexus/common/WallItem.qml": wall,
            "modules/nexus/pages/WallpaperAndStyle.qml": style, **grids}


def nexus_history():
    # Settings (Nexus) browsed like a browser: back and forward beside a page's title (the pages, and their sub-pages,
    # as they were shown; a sub-page's back arrow was the only way back), the mouse's back and forward buttons too; no
    # close button in its own window (Hyprland's close, and its title bar's, do that)
    state = read("modules/nexus/NexusState.qml")
    state = swap(state, """    function openSubPage(idx: int): void {
        subPageIdxStack.push(idx);
        subPageOpened(idx);
    }

    function closeSubPage(): void {
        subPageClosed();
        subPageIdxStack.pop();
    }

    onCurrentPageIdxChanged: subPageIdxStack.length = 0
""", """    function openSubPage(idx: int): void {
        subPageIdxStack.push(idx);
        subPageOpened(idx);
        remember(); // caelestia-overlay
    }

    function closeSubPage(): void {
        subPageClosed();
        subPageIdxStack.pop();
        remember(); // caelestia-overlay
    }

    // caelestia-overlay: where back and forward go: the pages, with their sub-pages, as they were shown
    property var here: ({ page: currentPageIdx, subs: [] })
    property var backStack: []
    property var forwardStack: []
    property bool travelling

    function remember(): void {
        const now = { page: currentPageIdx, subs: Array.from(subPageIdxStack) };
        if (now.page === here.page && String(now.subs) === String(here.subs))
            return;
        if (!travelling) {
            backStack = backStack.concat([here]);
            forwardStack = [];
        }
        here = now;
    }

    function go(to: var): void {
        travelling = true;
        if (to.page !== currentPageIdx) {
            currentPageIdx = to.page;
            subPageIdxStack = to.subs; // (opened by the page, made a frame later: StackPage)
        } else {
            let same = 0;
            while (same < Math.min(to.subs.length, subPageIdxStack.length) && to.subs[same] === subPageIdxStack[same])
                same++;
            while (subPageIdxStack.length > same)
                closeSubPage();
            for (const idx of to.subs.slice(same))
                openSubPage(idx);
        }
        remember();
        travelling = false;
    }

    function back(): void {
        if (!backStack.length)
            return;
        const to = backStack[backStack.length - 1];
        backStack = backStack.slice(0, -1);
        forwardStack = forwardStack.concat([here]);
        go(to);
    }

    function forward(): void {
        if (!forwardStack.length)
            return;
        const to = forwardStack[forwardStack.length - 1];
        forwardStack = forwardStack.slice(0, -1);
        backStack = backStack.concat([here]);
        go(to);
    }

    onCurrentPageIdxChanged: {
        subPageIdxStack.length = 0;
        remember(); // caelestia-overlay
    }
""", "history")

    nexus = read("modules/nexus/Nexus.qml")
    # (its shape none: a blob's drawn hidden or not)
    nexus = swap(nexus, """        implicitWidth: windowBtn.implicitWidth + (root.nState.isWindow ? Tokens.padding.extraSmall : Tokens.padding.small) * 2
        implicitHeight: windowBtn.implicitHeight + (root.nState.isWindow ? Tokens.padding.extraSmall : Tokens.padding.small)
""", """        // caelestia-overlay: none in a window (no close button there)
        implicitWidth: root.nState.isWindow ? 0 : windowBtn.implicitWidth + Tokens.padding.small * 2
        implicitHeight: root.nState.isWindow ? 0 : windowBtn.implicitHeight + Tokens.padding.small
""", "close button's shape")
    nexus = swap(nexus, """    IconButton {
        id: windowBtn
""", """    IconButton {
        id: windowBtn

        visible: !root.nState.isWindow // caelestia-overlay: no close button in a window
""", "close button")
    nexus = insert(nexus, "    NavPane {\n", """    // caelestia-overlay: the mouse's back and forward buttons (other buttons, and the wheel, go to what's under it)
    MouseArea {
        anchors.fill: parent
        z: 9
        acceptedButtons: Qt.BackButton | Qt.ForwardButton
        onPressed: mouse => mouse.button === Qt.BackButton ? root.nState.back() : root.nState.forward()
    }

""")

    base = swap(read("modules/nexus/common/PageBase.qml"), """            Loader {
                visible: active
                active: root.isSubPage
                asynchronous: true
                sourceComponent: IconButton {
                    icon: "arrow_back"
                    font: Tokens.font.icon.medium
                    type: IconButton.Tonal
                    isRound: true
                    inactiveColour: Colours.tPalette.m3surfaceContainerHigh
                    inactiveOnColour: Colours.palette.m3onSurfaceVariant
                    onClicked: root.nState.closeSubPage()
                }
            }
""", """            // caelestia-overlay: back and forward, as browsed (out of a sub-page as before when nothing's before it)
            HistoryButton {
                visible: root.nState.backStack.length > 0 || root.isSubPage
                icon: "arrow_back"
                onClicked: root.nState.backStack.length ? root.nState.back() : root.nState.closeSubPage()
            }

            HistoryButton {
                visible: root.nState.forwardStack.length > 0
                icon: "arrow_forward"
                onClicked: root.nState.forward()
            }
""", "back button")
    base = insert(base, "    VerticalFadeFlickable {\n", """    component HistoryButton: IconButton {
        font: Tokens.font.icon.medium
        type: IconButton.Tonal
        isRound: true
        inactiveColour: Colours.tPalette.m3surfaceContainerHigh
        inactiveOnColour: Colours.palette.m3onSurfaceVariant
    }

""")
    return {"modules/nexus/NexusState.qml": state, "modules/nexus/Nexus.qml": nexus, "modules/nexus/common/PageBase.qml": base}


def settings_open_at():
    # Settings (Nexus) opened at one of its pages, by the page's icon: "nexus openPage update" (the Super menu's "Update
    # apps"); and at Updates with what a check just found, starting the update or not ("nexus updates true <file>":
    # update-apps' notifications). In place of the old Updates app, which opened so
    rel = first("modules/Shortcuts.qml", "daemons/Shortcuts.qml")
    ipc = swap(read(rel), """        function open(): void {
            WindowFactory.create();
        }

        target: "nexus"
""", """        function open(): void {
            WindowFactory.create();
        }

        // caelestia-overlay: at a page, by its icon; at Updates with a check's list (a file; "" for none), started or not
        function openPage(icon: string): void {
            AgrosSettings.openAt = icon;
            WindowFactory.create();
        }

        function updates(start: bool, list: string): void {
            AgrosSettings.updatesStart = start;
            AgrosSettings.updatesList = list;
            openPage("update");
        }

        target: "nexus"
""", "nexus ipc")
    nexus = insert(read("modules/nexus/Nexus.qml"), "    signal close\n", """
    // caelestia-overlay: opened at a page (nexus openPage)
    Component.onCompleted: {
        const i = PageRegistry.pages.findIndex(p => p.icon === AgrosSettings.openAt);
        AgrosSettings.openAt = "";
        if (i >= 0)
            nState.currentPageIdx = i;
    }
""", before=False)
    return {rel: ipc, "modules/nexus/Nexus.qml": nexus}


def tray_click():
    # Collapsed tray: a click on its arrow opens it (not hovering). It closes on a click on the bar and its panels
    # outside the tray, or, as before, when the pointer leaves the bar for a window (not for a tray icon's menu). No
    # focus grab to close it on clicks in windows: that kept every window from scrolling while it was open
    # Builds on the dock and safe triangle features' versions of Bar.qml and Interactions.qml
    bar = read("modules/bar/Bar.qml")
    bar = swap(bar, """        if (ch?.entryId !== "tray")
            closeTray();

""", "", "close tray on hover")
    bar = swap(bar, """                popouts.hasCurrent = false;
                tray.expanded = true;
""", """                popouts.hasCurrent = false;
""", "open tray on hover")
    bar = insert(bar, "    function checkPopout(y: real): void {\n", """    // caelestia-overlay: whether y is on the tray (a click anywhere else closes it)
    function trayAt(y: real): bool {
        return (childAt(width / 2, y) as EntryWrapper)?.entryId === "tray";
    }

""")

    wrapper = read("modules/bar/BarWrapper.qml")
    wrapper = insert(wrapper, """    function closeTray(): void {
        (content.item as Bar)?.closeTray();
    }
""", """
    function trayAt(y: real): bool {
        return (content.item as Bar)?.trayAt(y) ?? false;
    }
""", before=False)

    tray = read("modules/bar/components/Tray.qml")
    tray = insert(tray, "        sourceComponent: Item {\n", """            // caelestia-overlay: the arrow opens and closes the tray (not hovering), lit while hovered. Its hover tint
            // only, as a StateLayer's: that one's click ripple stayed over the tint for seconds after each click, a
            // second, darker level
            MouseArea {
                id: arrowHighlight

                parent: root.parent // outside the tray, which clips its contents (it cut the circle in half)
                z: 1 // in front: the tray's hidden icons lie under the arrow while it's collapsed and would take the click
                visible: root.visible
                x: root.x + expandIcon.x + (expandIcon.width - width) / 2
                y: root.y + expandIcon.y + expandIconInner.y + expandIconInner.height / 2 - height / 2
                implicitWidth: implicitHeight
                implicitHeight: expandIconInner.implicitHeight + Tokens.padding.small
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.expanded = !root.expanded

                StyledRect {
                    anchors.fill: parent
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3onSurface
                    // (lighter than a StateLayer's 8%: as it shows under a popout opened beside it, the calendar's,
                    // which is the one wanted; at 8% it was a second, heavier level with nothing open)
                    opacity: arrowHighlight.containsMouse ? 0.03 : 0

                    Behavior on opacity {
                        Anim {}
                    }
                }
            }


""", before=False)
    # (a click anywhere but the tray closing it: drawers/Controller.qml)
    return {"modules/bar/Bar.qml": bar, "modules/bar/BarWrapper.qml": wrapper, "modules/bar/components/Tray.qml": tray}


def lock_refresh():
    # Caps/Num Lock badges: Caelestia reads the locks once at start, then only on those keys, so a wrong state at
    # login (Caps shown on when it's off) stays. Read them again when the keymap or config changes, and once more
    # shortly after start, all inside the shell (Caelestia's main fix, PR #1899, binds a remapped Caps key only)
    rel = "services/Hypr.qml"
    s = read(rel)
    s = insert(s, "                root.reloadDynamicConfs();\n", "                extras.refreshDevices();\n", before=False)
    s = insert(s, """            } else if (["workspace", "moveworkspace", "activespecial", "focusedmon"].includes(n)) {""",
               """            } else if (n === "activelayout") {
                extras.refreshDevices();
""")
    s = append_block(s, """
    Timer {
        running: true
        interval: 2000
        onTriggered: extras.refreshDevices()
    }
}
""")
    return {rel: s}


def sidebar_notifs_only():
    # The notification sidebar (top-right hover) alone: Caelestia also opens the utilities panel under it (keep awake,
    # screen recording, quick toggles). That panel opens on its own (bottom-right corner, Super+K), with the sidebar or not
    rel = "modules/utilities/Wrapper.qml"
    s = read(rel)
    # (Caelestia's main names the utilities' own part first, showUtils; 2.6.0 asks the sidebar's own shouldBeActive)
    s = swap_one_of(s, ("    readonly property bool shouldBeActive: screenState.sidebar || (screenState.utilities",
                        "    readonly property bool shouldBeActive: screenState.sidebar || showUtils\n",
                        "    readonly property bool shouldBeActive: sidebar.shouldBeActive || showUtils\n"),
                    lambda old: old.replace("screenState.sidebar || ", "").replace("sidebar.shouldBeActive || ", ""),
                    "utilities shouldBeActive")
    # Its contents stay built while it's hidden, so its height is known before it ever opens: the sidebar ends where
    # its top is (sidebar_shape), on any screen
    old = "        active: root.shouldBeActive || root.visible\n"
    s = swap(s, old, "        active: true\n", "utilities loader")
    # ...and laid out: Qt doesn't lay out hidden items (the quick toggles row came out 46 px short). Closed, it sits
    # below the screen and fully transparent, which Qt doesn't draw
    old = "    visible: offsetScale < 1\n"
    s = swap(s, old, "    visible: true\n", "utilities visible")
    # Built while hidden, its recorder card held Caelestia's recorder check (pidof every second, meant only while the
    # panel shows) for good: held only while the panel is open
    card = "modules/utilities/cards/Record.qml"
    # (Caelestia's main: a ServiceRef, let go of with its service null)
    hold = "    ServiceRef {\n        service: Recorder\n    }\n"
    r = swap_one_of(read(card), (hold, """    Ref {
        service: Recorder
    }
"""), lambda old: """    // caelestia-overlay (sidebar_notifs_only): the recorder checked only while the panel is open (it stays built)
    ServiceRef {
        service: root.screenState.utilities ? Recorder : null
    }
""" if old == hold else """    // caelestia-overlay (sidebar_notifs_only): the recorder checked only while the panel is open (it stays built)
    readonly property bool agrosShown: root.screenState.utilities
    onAgrosShownChanged: Recorder.refCount += agrosShown ? 1 : -1
    Component.onCompleted: {
        if (agrosShown)
            Recorder.refCount++;
    }
    Component.onDestruction: {
        if (agrosShown)
            Recorder.refCount--;
    }
""", "the recorder card's hold")
    return {rel: s, card: r}


def amoled():
    # Settings' AMOLED black (look.amoled in ~/.config/dots/settings.json, read as it changes): in dark mode the scheme's
    # backgrounds pure black, the bar, its border and the panels (background, surface and the lowest containers), the
    # surfaces on them darkened to match; the scheme read again as it's turned on or off
    if scheme_module():
        # Caelestia after 2.6.0 makes its colours in C++ (caelestia-lib), no QML of theirs to change: so where the shell
        # uses them, in every file as the other features leave them (amoled runs last, apply_all), the backgrounds
        # through AgrosAmoled.black and the surfaces on them .dark
        black = "background|surface|surfaceDim|surfaceContainerLowest|surfaceContainerLow"
        dark = "surfaceContainer|surfaceContainerHigh|surfaceContainerHighest|surfaceVariant|surfaceBright"
        use = re.compile(rf"\bColours\.t?[pP]alette\.m3(?:({black})|({dark}))\b")
        out = {}
        for dirpath, _, names in os.walk(dst):
            for name in names:
                rel = os.path.relpath(os.path.join(dirpath, name), dst)
                if not name.endswith(".qml") or rel.startswith("services/"):  # (theirs: the shell's state, no backgrounds)
                    continue
                s = read(rel)
                new = use.sub(lambda m: f"AgrosAmoled.{'black' if m[1] else 'dark'}({m[0]})", s)
                if new != s:
                    if not re.search(r"^import qs\.services$", new, re.M):
                        new = re.sub(r"^import ", "import qs.services\nimport ", new, count=1, flags=re.M)
                    out[rel] = new
        if not out:
            raise LookupError("the scheme's colours in use")
        return {**out, **components("services/AgrosAmoled.qml", "services/DotsSettings.qml")}
    rel = "services/Colours.qml"
    c = swap(read(rel), """    function load(data: string, isPreview: bool): void {
        const colours = isPreview ? preview : current;
        const scheme = JSON.parse(data);
""", """    // caelestia-overlay (amoled): Settings' AMOLED black (on unless the settings say it's off: none, or unreadable,
    // on), and the scheme last read, to read again as it changes
    readonly property bool amoled: DotsSettings.values["look.amoled"] !== false
    property string lastScheme

    onAmoledChanged: if (lastScheme)
        load(lastScheme, false)

    function load(data: string, isPreview: bool): void {
        const colours = isPreview ? preview : current;
        const scheme = JSON.parse(data);
        if (!isPreview)
            lastScheme = data;
""", "the scheme's loading")
    c = swap(c, """            if (colours.hasOwnProperty(propName))
                colours[propName] = `#${colour}`;
        }
    }
""", """            if (colours.hasOwnProperty(propName))
                colours[propName] = `#${colour}`;
        }

        // caelestia-overlay (amoled): dark, its backgrounds black, the surfaces on them (cards, pills, the bar's
        // entries) darkened to match, still apart from it and each other, their tint kept
        if (amoled && scheme.mode !== "light") {
            for (const name of ["m3background", "m3surface", "m3surfaceDim", "m3surfaceContainerLowest", "m3surfaceContainerLow"])
                if (colours.hasOwnProperty(name))
                    colours[name] = "#000000";
            for (const name of ["m3surfaceContainer", "m3surfaceContainerHigh", "m3surfaceContainerHighest", "m3surfaceVariant", "m3surfaceBright"])
                if (colours.hasOwnProperty(name))
                    colours[name] = Qt.darker(colours[name], 1.7);
        }
    }
""", "the scheme's colours")
    # Both read before the shell's first frame, not as they load: it showed Caelestia's default dark for a moment (its
    # border and bar grey, then black) as it started
    c = swap(c, """    FileView {
        path: `${Paths.state}/scheme.json`
        watchChanges: true
""", """    FileView {
        id: schemeFile

        path: `${Paths.state}/scheme.json`
        blockLoading: true // caelestia-overlay (amoled): read at the start, below
        watchChanges: true
""", "the scheme's file")
    c = swap(c, "    Component.onCompleted: root.requestReloadHyprRules()\n", """    Component.onCompleted: {
        root.requestReloadHyprRules();
        // caelestia-overlay (amoled): the scheme read now (the settings already are, DotsSettings): the first frame in its colours
        const scheme = schemeFile.text();
        if (scheme)
            root.load(scheme, false);
    }
""", "the colours' start")
    return {rel: c, **components("services/DotsSettings.qml")}


def cursor_blink_rest():
    # A text field's cursor stops blinking 10 s after the last key, click or focus in it, solid till the next (GTK's
    # way): each blink redrew its window (the Super menu's, the bar's with a bottom bar) about 13 times, and the shell's
    # other windows once, so an open Super menu kept the graphics card busy for as long as it stayed open
    rel = "components/controls/TextCursor.qml"
    if os.path.exists(os.path.join(src, rel)):
        # (Caelestia after 2.6.0: the cursor its own part, of text fields and areas alike, its field root.editor)
        s = swap(read(rel), """                enableBlink.restart();
            }
        }
""", """                enableBlink.restart();
                blinking.restart(); // caelestia-overlay (cursor_blink_rest)
            }
        }

        // caelestia-overlay (cursor_blink_rest): blinking again as it's focused
        function onActiveFocusChanged(): void {
            if (root.editor.activeFocus)
                blinking.restart();
        }
""", "the cursor's moves")
        s = swap(s, """        interval: 500
        onTriggered: root.disableBlink = false
    }
""", """        interval: 500
        onTriggered: root.disableBlink = false
    }

    // caelestia-overlay (cursor_blink_rest): how long it blinks after the last key, click or focus; then solid
    Timer {
        id: blinking

        interval: 10000
        onTriggered: root.opacity = 1
    }
""", "the cursor's blink start")
        s = swap(s, "        running: root.editor.activeFocus && root.editor.cursorVisible && !root.disableBlink\n",
                 "        running: root.editor.activeFocus && root.editor.cursorVisible && !root.disableBlink && blinking.running\n",
                 "the cursor's blink")
        return {rel: s}
    rel = "components/controls/TextFieldBase.qml"
    s = swap(read(rel), """                    enableBlink.restart();
                }
            }
""", """                    enableBlink.restart();
                    blinking.restart(); // caelestia-overlay (cursor_blink_rest)
                }
            }

            // caelestia-overlay (cursor_blink_rest): blinking again as it's focused
            function onActiveFocusChanged(): void {
                if (root.activeFocus)
                    blinking.restart();
            }
""", "the cursor's moves")
    s = swap(s, """            interval: 500
            onTriggered: cursor.disableBlink = false
        }
""", """            interval: 500
            onTriggered: cursor.disableBlink = false
        }

        // caelestia-overlay (cursor_blink_rest): how long it blinks after the last key, click or focus; then solid
        Timer {
            id: blinking

            interval: 10000
            onTriggered: cursor.opacity = 1
        }
""", "the cursor's blink start")
    s = swap(s, "            running: root.activeFocus && root.cursorVisible && !cursor.disableBlink\n",
             "            running: root.activeFocus && root.cursorVisible && !cursor.disableBlink && blinking.running\n",
             "the cursor's blink")
    return {rel: s}


def gauges_settle():
    # The dashboard's gauges (CPU, memory, storage; the Performance tab's too): a change under 5 points straight there,
    # larger ones glide as before. Each reading (every second or so) glided, one into the next, so an open dashboard
    # never stopped redrawing
    glide = re.compile(r"^( *)Behavior on clampedVal \{\n\1    Anim \{\}\n\1\}\n", re.M)
    out, n = {}, 0
    for rel in ("modules/dashboard/dash/Resources.qml", "modules/dashboard/performance/HeroCard.qml",
                "modules/dashboard/performance/MemoryCard.qml", "modules/dashboard/performance/StorageCard.qml"):
        def settled(m):
            nonlocal n
            n += 1
            i, g = m[1], f"glide{n}"
            return (f"{i}Behavior on clampedVal {{\n{i}    id: {g}\n\n"
                    f"{i}    // caelestia-overlay (gauges_settle): under 5 points, straight there\n"
                    f"{i}    Anim {{\n{i}        duration: Math.abs({g}.targetValue - ({g}.targetProperty.object as CircularProgress).clampedVal) < 0.05 ? 0 : Tokens.anim.durations.expressiveDefaultSpatial\n{i}    }}\n{i}}}\n")
        s, k = glide.subn(settled, read(rel))
        if not k:
            raise LookupError(f"the gauge's animation in {rel}")
        out[rel] = s
    return out


def notifs_neutral():
    # Notification icons, badges and counts in one neutral colour (Caelestia uses the error colour for critical ones
    # and the theme's secondary, pink here, for normal ones): every urgency gets the low-urgency colours. The same in
    # the pop-ups and the sidebar
    value = r"Colours\.(?:t?[Pp]alette\.\w+|layer\(Colours\.palette\.\w+, \d+\))"
    who = r"root\.(?:modelData\.)?urgency"
    three = re.compile(rf"{who} === NotificationUrgency\.Critical \? {value} : {who} === NotificationUrgency\.Low \? ({value}) : {value}")
    two = re.compile(rf"{who} === NotificationUrgency\.Critical \? {value} : ({value})")
    out = {}
    widgets = "components/widgets/notifs"
    if os.path.isdir(os.path.join(src, widgets)):
        # Caelestia's main: the notifications' own widgets (pop-ups, sidebar and lock screen alike), its critical ones
        # in the theme's colours in their card and text too. Their colour picks only, not their shape or spacing
        v = r"[\w.]+(?:\([^()]*\))?"
        crit = r"(?<![\w.])(?<!&& )(?:[\w.]*urgency === NotifData\.Critical|root\.critical)(?: && [^?]+)?"
        low = r"(?:[\w.]*urgency === NotifData\.Low|root\.low)"
        three = re.compile(rf"{crit} \? {v} : {low} \? ({v}) : ({v})")
        two = re.compile(rf"{crit} \? {v} : ({v})")
        colour = re.compile(r"\bcolor:|\w*[cC]olour\b|\bconst col? =")
        for name in sorted(os.listdir(os.path.join(src, widgets))):
            rel = f"{widgets}/{name}"
            lines = read(rel).split("\n")
            for i, line in enumerate(lines):
                if colour.search(line):
                    # (the icon in the low-urgency colours as in 2.6.0; text in a normal one's, not dimmed)
                    lines[i] = two.sub(r"\1", three.sub(r"\1" if name == "NotifAvatar.qml" else r"\2", line))
            s = "\n".join(lines)
            if s != read(rel):
                out[rel] = s
        if not out or any(colour.search(l) and re.search(r"Critical \?|Critical && |critical \?", l)
                          for s in out.values() for l in s.split("\n")):
            raise LookupError("urgency colours in the notification widgets")
        return out
    for rel in ("modules/sidebar/NotifGroup.qml", "modules/notifications/Notification.qml"):
        s, n3 = three.subn(r"\1", read(rel))
        s, n2 = two.subn(r"\1", s)
        if not n3 + n2 or "NotificationUrgency.Critical ?" in s:
            raise LookupError(f"urgency colours in {rel}")
        out[rel] = s
    return out


def notif_click():
    # Clicking a notification runs its action (the one named "default", which is what a click means, else its only
    # one), like its button: in the notification center too, where a click did nothing (Caelestia only does it on
    # pop-ups, and only for a notification with a single action). And it brings the app that sent it to the front, or
    # opens it, as on Windows: dots.focus_app in ~/.config/caelestia/user/windows.lua (apps can't raise themselves from a
    # notification: no activation token)
    pick = 'actions.find(a => a.identifier === "default") ?? (actions.length === 1 ? actions[0] : null)'
    if not os.path.exists(os.path.join(src, "services/NotifData.qml")):
        # Caelestia's main runs the action on a click itself, in the pop-ups and the notification center (C++ NotifData,
        # invokeDefaultAction): the app brought forward after it, as openApp below
        def focus(n, pad):
            return f"""{pad}// caelestia-overlay (notif_click): its app to the front (or opened): dots.focus_app in user/windows.lua
{pad}const agrosEntry = {n}.hints?.["desktop-entry"] || ({n}.appName ? (DesktopEntries.heuristicLookup({n}.appName)?.id ?? "") : "");
{pad}const agrosLua = s => JSON.stringify(String(s ?? "").replace(/[\\x00-\\x1f]/g, " "));
{pad}Quickshell.execDetached(["hyprctl", "eval", `dots.focus_app(${{agrosLua(agrosEntry)}}, ${{agrosLua({n}.appName)}}, ${{!{n}.actions.length}})`]);
"""
        popup_rel, center_rel = "modules/notifications/Content.qml", "components/widgets/notifs/NotifGroupList.qml"
        popup = swap(read(popup_rel), """                    if (GlobalConfig.notifs.actionOnClick && event.button === Qt.LeftButton && !dragged && card.single)
                        card.notifs[0].invokeDefaultAction();
""", """                    if (GlobalConfig.notifs.actionOnClick && event.button === Qt.LeftButton && !dragged && card.single) {
                        card.notifs[0].invokeDefaultAction();
""" + focus("card.notifs[0]", " " * 24) + "                    }\n", "pop-up click")
        center = swap(read(center_rel), """                if (GlobalConfig.notifs.actionOnClick && event.button === Qt.LeftButton && !dragged)
                    modelData.invokeDefaultAction();
""", """                if (GlobalConfig.notifs.actionOnClick && event.button === Qt.LeftButton && !dragged) {
                    modelData.invokeDefaultAction();
""" + focus("modelData", " " * 20) + "                }\n", "notification center click")
        return {popup_rel: popup, center_rel: center}
    data = insert(read("services/NotifData.qml"), """    property bool popup
""", """    // caelestia-overlay: the app that sent this, to the front (or opened): dots.focus_app in user/windows.lua
    // launch false: its action already started something (the app itself opening twice could undo that)
    function openApp(launch: bool): void {
        // Many apps name only themselves ("Proton VPN"), not their launcher entry: found by that name then, as
        // Caelestia finds their icon (not for no name: that finds an unrelated app)
        const entry = notification?.desktopEntry || (appName ? (DesktopEntries.heuristicLookup(appName)?.id ?? "") : "");
        // (JSON's quoting as Lua's: the same but for control characters, \\u00XX in JSON, which Lua can't read)
        const lua = s => JSON.stringify(String(s ?? "").replace(/[\\x00-\\x1f]/g, " "));
        Quickshell.execDetached(["hyprctl", "eval", `dots.focus_app(${lua(entry)}, ${lua(appName)}, ${launch})`]);
    }

""")
    popup = swap(read("modules/notifications/Notification.qml"), """            if (actions.length === 1)
                actions[0].invoke();
""", f"""            // invoke?.(): restored notifications (after a restart) keep their actions without it
            const action = {pick};
            action?.invoke?.();
            root.modelData.openApp(!action?.invoke);
""", "pop-up click")
    center = insert(read("modules/sidebar/NotifGroupList.qml"), """
            ParallelAnimation {
                running: notif.modelData?.closed ?? false
""", f"""            // caelestia-overlay: a click runs the notification's action and brings its app forward, as on its pop-up
            onClicked: event => {{
                if (!GlobalConfig.notifs.actionOnClick || event.button !== Qt.LeftButton)
                    return;
                const actions = modelData?.actions ?? [];
                const action = {pick};
                action?.invoke?.();
                modelData?.openApp(!action?.invoke);
            }}
""")
    return {"services/NotifData.qml": data, "modules/notifications/Notification.qml": popup,
            "modules/sidebar/NotifGroupList.qml": center}


def sidebar_shape():
    # Notification sidebar: no divider at its bottom, and it ends where the utilities panel (bottom right) starts
    # instead of running to the bottom of the screen
    content = read("modules/sidebar/Content.qml")
    old = """
        StyledRect {
            Layout.topMargin: Tokens.padding.large - layout.spacing
            Layout.fillWidth: true
            implicitHeight: 1

            color: Colours.tPalette.m3outlineVariant
        }
"""
    content = swap(content, old, "", "sidebar divider")
    # The clear button floats over the last notification: a stronger shadow sets it apart on the dark cards
    dock = read("modules/sidebar/NotifDock.qml")
    old = "                level: clearBtn.stateLayer.containsMouse ? 4 : 3\n"
    dock = swap(dock, old, "                level: 5\n                color: Qt.alpha(Colours.palette.m3shadow, 1)\n", "clear button shadow")
    if not palette_has_shadow():  # 2.7.0: no shadow colour, "black" instead
        dock = dock.replace("Colours.palette.m3shadow", '"black"')
    # Free-standing now, so the same gap under the notifications card as at its left (it had none: the panel ran on
    # into the utilities one)
    wrapper = read("modules/sidebar/Wrapper.qml")
    old = "        anchors.bottomMargin: 0\n"
    wrapper = swap(wrapper, old, "        anchors.bottomMargin: anchors.leftMargin - 2\n", "sidebar bottom margin")
    # (where it ends, its join with the utilities panel, the volume panel's closed shape: drawers/, split_windows)
    return {"modules/sidebar/Content.qml": content, "modules/sidebar/NotifDock.qml": dock,
            "modules/sidebar/Wrapper.qml": wrapper}


def sidebar_alone():
    # The notification sidebar is shorter now, so panels that sat beside it look wrong:
    # - not while the power menu (session) is shown: it doesn't open, and closes if the power menu opens
    # - the volume/brightness slider closes at once when it opens (beside the shorter sidebar it hung below it)
    sidebar = swap(read("modules/sidebar/Wrapper.qml"),
                   "    readonly property bool shouldBeActive: screenState.sidebar && Config.sidebar.enabled\n",
                   "    readonly property bool shouldBeActive: screenState.sidebar && Config.sidebar.enabled && !screenState.session\n",
                   "sidebar shouldBeActive")
    osd = read("modules/osd/Wrapper.qml")
    osd = swap(osd, "!(screenState.utilities && Config.utilities.enabled)\n",
               "!(screenState.utilities && Config.utilities.enabled) && !screenState.sidebar\n", "osd shouldBeActive")
    osd = swap(osd, "    visible: offsetScale < 1\n", "    visible: offsetScale < 1 && !screenState.sidebar\n", "osd visible")
    # (its hover not with the power menu open, the power menu's closed shape: drawers/, split_windows)
    return {"modules/sidebar/Wrapper.qml": sidebar, "modules/osd/Wrapper.qml": osd}


def sidebar_from_top():
    # The notification sidebar slides down from the top, like the utilities panel slides up from the bottom (it came
    # in from the right). Closed, it waits above the screen; hovering the top edge over it opens it
    wrapper = swap(read("modules/sidebar/Wrapper.qml"), "    anchors.rightMargin: (-implicitWidth - 5) * offsetScale\n",
                   "    anchors.rightMargin: 0\n", "sidebar slide")
    # Its grey card hangs from the top border, as it looks while sliding down: flush with the top (no gap), its top
    # corners square. Open, it had its own rounded top corners a few pixels under the border, an inward notch at the
    # top-left that showed only once it was fully down
    wrapper = insert(wrapper, "        anchors.bottomMargin: anchors.leftMargin - 2\n", "        anchors.topMargin: 0\n",
                     before=False)
    content = swap(read("modules/sidebar/Content.qml"), """            radius: Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainerLow
""", """            radius: Tokens.rounding.large
            topLeftRadius: 0
            topRightRadius: 0
            color: Colours.tPalette.m3surfaceContainerLow
""", "sidebar card corners")
    # (its slide and its hover trigger along the top: drawers/, split_windows)
    return {"modules/sidebar/Wrapper.qml": wrapper, "modules/sidebar/Content.qml": content}


def sidebar_fit():
    # The notification sidebar as tall as what's in it (its notifications, or the "all up to date" picture), at most
    # half the screen (then it scrolls, a shadow at its bottom while there's more below), not the whole height down to the utilities panel: its height to fit
    # (fitHeight), which the split windows' panels (drawers/PanelsRight.qml, PanelsLeft.qml) give it, capped
    dock = read("modules/sidebar/NotifDock.qml")
    dock = swap(dock, "    anchors.fill: parent\n    anchors.margins: Tokens.padding.medium\n", """    anchors.fill: parent
    anchors.margins: Tokens.padding.medium

    // caelestia-overlay (sidebar_fit): its height to fit, around the margins: the title, then the notifications and
    // below them room for the clear button (no longer over the last one), or the picture; both while they cross-fade
    readonly property real fitHeight: anchors.margins * 2 + title.anchors.margins + title.implicitHeight + clipRect.anchors.topMargin
        + Math.max(notifCount > 0 ? notifList.implicitHeight + ((clear.item as Item)?.implicitHeight ?? 0) + clear.anchors.margins : 0,
                   (empty.item as Item)?.implicitHeight ?? 0)
""", "notif dock size")
    dock = swap(dock, """        Loader {
            asynchronous: true
            anchors.centerIn: parent
""", """        Loader {
            id: empty

            asynchronous: true
            anchors.centerIn: parent
""", "notif dock picture")
    dock = swap(dock, """    Loader {
        asynchronous: true
        anchors.right: parent.right
        anchors.bottom: parent.bottom
""", """    Loader {
        id: clear

        asynchronous: true
        anchors.right: parent.right
        anchors.bottom: parent.bottom
""", "notif dock clear button")
    # More below than shows (it scrolls): a shadow rising from its bottom edge, gone once scrolled to the end
    dock = swap(dock, """                container: view
            }
        }
""", """                container: view
            }
        }

        // caelestia-overlay (sidebar_fit): more below, a shadow at the bottom
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            implicitHeight: Tokens.padding.large * 4
            opacity: view.contentHeight > view.height + 1 && !view.atYEnd ? 1 : 0
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Qt.alpha(Colours.palette.m3shadow, 0)
                }
                GradientStop {
                    position: 1
                    color: Qt.alpha(Colours.palette.m3shadow, 0.6)
                }
            }

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }
""", "notif dock list end")
    if not palette_has_shadow():  # 2.7.0: no shadow colour, "black" instead
        dock = dock.replace("Colours.palette.m3shadow", '"black"')
    content = swap(read("modules/sidebar/Content.qml"), """            NotifDock {
""", """            NotifDock {
                id: dock

""", "sidebar dock")
    content = insert(content, "    required property ScreenState screenState\n", """
    // caelestia-overlay (sidebar_fit)
    readonly property real fitHeight: dock.fitHeight
""", before=False)
    wrapper = insert(read("modules/sidebar/Wrapper.qml"), "    readonly property Props props: Props {}\n", """    // caelestia-overlay (sidebar_fit): its height to fit what's in it (0 until it first opens)
    readonly property real fitHeight: content.item ? (content.item as Content).fitHeight + content.anchors.topMargin + content.anchors.bottomMargin : 0
""", before=False)
    return {"modules/sidebar/NotifDock.qml": dock, "modules/sidebar/Content.qml": content,
            "modules/sidebar/Wrapper.qml": wrapper}


def sidebar_close_settled():
    # The notification sidebar closes without bouncing back. Every panel slides on Caelestia's expressive curve, which
    # overshoots its end and comes back: closing, past fully hidden and back to it. The sidebar's shape (drawn behind
    # it from its place, shown or not) hangs from the top border, so coming back it dropped a sliver into view again
    # for a moment at the end; a panel that slides to its own edge hides that. Closing on Caelestia's emphasized curve
    # instead (no overshoot), as long; opening as before
    return {"modules/sidebar/Wrapper.qml": swap(read("modules/sidebar/Wrapper.qml"), """    Behavior on offsetScale {
        Anim {}
    }
""", """    Behavior on offsetScale {
        id: offsetBehavior

        // caelestia-overlay: closing (going to 1) on a curve that doesn't overshoot, as long as opening
        Anim {
            type: offsetBehavior.targetValue > 0.5 ? Anim.Emphasized : Anim.DefaultSpatial
            duration: Tokens.anim.durations.expressiveDefaultSpatial
        }
    }
""", "sidebar offset animation")}


def launcher_fullscreen():
    # The Super menu (launcher) opens over a fullscreen game or video too (Caelestia ignores the key then), taking
    # clicks while open. shell.json's general.showOverFullscreen keeps Caelestia above fullscreen windows (Hyprland
    # doesn't move it there if that only starts as the menu opens); notifs.fullscreen and utilities.toasts.fullscreen
    # keep pop-ups off them as before
    shortcuts = first("modules/Shortcuts.qml", "daemons/Shortcuts.qml")
    sc = read(shortcuts)
    sc = swap(sc, "            if (!root.launcherInterrupted && !root.hasFullscreen) {\n",
              "            if (!root.launcherInterrupted) {\n", "launcher key")
    sc = swap(sc, '["launcher", "session", "dashboard"].includes(drawer)', '["session", "dashboard"].includes(drawer)',
              "launcher ipc")
    # Every panel's key too (dashboard, power menu, sidebar, utilities, Super+K), with the whole shell, as the Super
    # menu's; not when shell.json keeps Caelestia off fullscreen windows (opened under the game, unseen)
    # (whatever its test: 2.6.0 asks Hypr, its special workspace too; one line, not a block. 2.6.0 imports Caelestia.Config)
    head = "    readonly property bool hasFullscreen: "
    if sc.count(head) != 1 or sc[sc.index(head):].split("\n", 1)[0].endswith("{"):
        raise LookupError("panels over fullscreen")
    i = sc.index(head) + len(head)
    j = sc.index("\n", i)
    sc = sc[:i] + f"!GlobalConfig.general.showOverFullscreen && ({sc[i:j]})" + sc[j:]
    if "import Caelestia.Config\n" not in sc:
        sc = insert(sc, "import Caelestia\n", "import Caelestia.Config\n", before=False)
    # (the shell hidden over a fullscreen window till a panel opens, the click mask: drawers/PartWindow.qml)
    # The bar kept loaded there, hidden (nothing of it drawn): unloaded, every Super press over a game made it anew, its
    # workspaces, tray and clock loaded in the background, and under the game's load they were often still missing as it
    # showed. (On the line's end: bar_side's changes end on its start, whichever goes first)
    bw = "modules/bar/BarWrapper.qml"
    w = swap(read(bw), "        active: root.shouldBeVisible\n",
             "        active: root.shouldBeVisible || root.fullscreen && !root.disabled && Config.bar.persistent // caelestia-overlay: kept loaded, hidden, over a fullscreen window (launcher_fullscreen)\n",
             "the bar kept loaded over a fullscreen window")
    return {shortcuts: sc, bw: w}


def minimised_in_workspaces():
    # A workspace in the bar shows its minimised windows too, dimmed as in the dock: they wait on special:minimised-N
    # (user/windows.lua), so their icons left it, and a game left with Alt+Tab never had one (the bar is hidden
    # whenever the game shows)
    # shortcut: a workspace with only minimised windows isn't listed unless it's the one you're on (Workspaces.qml
    # goes by Hyprland's workspaces, and that one is gone); list it there when someone misses it
    hypr = "services/Hypr.qml"
    h = swap(read(hypr), "t => t.workspace?.address === ws && !isToplevelIgnored(t, ignoredTags)",
             "t => (t.workspace?.address === ws || t.workspace?.address === `special:minimised-${ws}`)"
             " && !isToplevelIgnored(t, ignoredTags)", "a workspace's windows")
    rel = "modules/bar/components/workspaces/Workspace.qml"
    w = swap(read(rel), "                    opacity: LazyListView.adding || LazyListView.removing ? 0 : 1\n",
             "                    opacity: LazyListView.adding || LazyListView.removing ? 0 :"
             " modelData.workspace?.address === root.ws ? 1 : 0.5 // caelestia-overlay: a minimised window's, dimmed\n",
             "window icon's opacity")
    return {hypr: h, rel: w}


def workspace_hover():
    # Each workspace in the bar lights up under the mouse like the power button (Caelestia's StateLayer: hover
    # highlight, click ripple). It takes the clicks too, doing what the shared click area over them did, except that
    # clicking the workspace you're on no longer opens a special workspace
    ws = insert(read("modules/bar/components/workspaces/Workspace.qml"), """    Component {
        id: shapeComponent
""", """    // caelestia-overlay: hover highlight and click, like the power button
    StateLayer {
        anchors.fill: undefined
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        implicitWidth: Tokens.sizes.bar.innerWidth - Tokens.padding.small // the indicator's size: a circle, a pill with window icons
        implicitHeight: root.LazyListView.visibleHeight // the list lays its items out by this; their height stays 0
        radius: Tokens.rounding.full
        // Clicking the workspace you're on does nothing (Caelestia opened a special workspace). (Number: a newer
        // Caelestia gives ws as text, "3", and drops Hypr.activeWsId)
        onClicked: {
            if (Hypr.focusedWorkspace?.id === Number(root.ws))
                return;
            // Both screens to their column (user/workspaces.lua), as Super+N does; Caelestia's switches only this one
            Quickshell.execDetached(["hyprctl", "eval", `dots.goto_workspace(${root.ws})`]);
        }
    }

""")
    # (here because this feature puts the file in the overlay) A window's icon before Hyprland has given its details
    # (lastIpcObject comes a moment after the window): Caelestia's threw "Value is undefined" as each window opened
    ws = swap(ws, "Icons.getAppCategoryIcon(modelData.lastIpcObject.class, ",
              'Icons.getAppCategoryIcon(modelData.lastIpcObject?.class ?? "", ', "window icon's class")
    wss = swap_block(read("modules/bar/components/workspaces/Workspaces.qml"),
                     "        MouseArea {\n            anchors.fill: workspaces\n", "", "workspaces click area",
                     must="Hypr.focusWorkspace(")
    wss = wss.replace("\n\n\n", "\n\n")
    return {"modules/bar/components/workspaces/Workspace.qml": ws,
            "modules/bar/components/workspaces/Workspaces.qml": wss}


def window_peek():
    # Window peek, like Windows' Aero Peek: resting the pointer on a live preview for a moment shows what it shows alone
    # on the desktop, the other windows out of sight, until the pointer leaves it: a window's (the dock's popout) that
    # window, a workspace's (the bar's workspace picker) every window on it. WindowPeek.qml (a service) holds what, after
    # the delay, and has the other windows on its screen fade out (dots.peek_screen, ~/.config/caelestia/user/windows.lua:
    # a tag and its rule, taken off after): the windows as Hyprland draws them over the real desktop, no focus,
    # workspace or stacking change. Windows on a workspace not being shown: every window there fades out and pictures of
    # them are drawn instead (PeekLayer.qml, in the drawers' window, under the bar and its popouts), as showing their
    # workspace would move your view
    def hover(indent, target):
        pad = " " * indent
        return (f"{pad}// caelestia-overlay: resting on it shows what it shows alone on the desktop (WindowPeek)\n"
                f"{pad}HoverHandler {{\n"
                f"{pad}    property var peeked\n\n"
                f"{pad}    onHoveredChanged: {{\n"
                f"{pad}        if (hovered) {{\n"
                f"{pad}            peeked = {target};\n"
                f"{pad}            WindowPeek.enter(peeked);\n"
                f"{pad}        }} else {{\n"
                f"{pad}            WindowPeek.exit(peeked);\n"
                f"{pad}        }}\n"
                f"{pad}    }}\n"
                f"{pad}    Component.onDestruction: if (hovered) WindowPeek.exit(peeked)\n"
                f"{pad}}}\n")

    # (the picture put in the shell by drawers/, split_windows)
    files = components("services/WindowPeek.qml", "modules/drawers/PeekLayer.qml", "services/AgrosHdr.qml",
                       "services/HdrPreview.qml", "services/hdr-preview.frag.qsb", "services/DotsSettings.qml")
    # The previews (each only where its feature put it in: the dock's popout, the workspace preview)
    menu, ws = "modules/bar/popouts/DockMenu.qml", "modules/bar/popouts/WorkspacePreview.qml"
    if not os.path.exists(os.path.join(dst, menu)) and not os.path.exists(os.path.join(dst, ws)):
        raise LookupError("no window previews (the bar dock and workspace previews are off)")
    if os.path.exists(os.path.join(dst, menu)):
        m = insert(read(menu), "                ScreencopyView {\n                    id: preview\n\n", hover(20, "previewBox.modelData") + "\n",
                   before=False)
        m = insert(m, "                            captureSource: root.shows(tile.modelData) ? tile.modelData.wayland : null // qmllint disable unresolved-type\n",
                   hover(28, "tile.modelData"), before=False)
        files[menu] = m
    if os.path.exists(os.path.join(dst, ws)):
        # (on the preview as a whole: every window of that workspace shown. Over the click area too, which a handler of
        # its parent still sees hover through)
        files[ws] = insert(read(ws), "        // A click goes to the workspace\n", hover(8, "root.workspace") + "\n")
    return files


def sidebar_with_utilities():
    # Super+K (Caelestia's "show all": the launcher, dashboard, volume slider and utilities panel) opens the notification
    # sidebar too, with the utilities panel joined under it (sidebar_shape). The launcher closing (Esc) closes them all
    # unless hovered: Caelestia's left the utilities panel open until the pointer moved
    shortcuts = first("modules/Shortcuts.qml", "daemons/Shortcuts.qml")
    sc = swap(read(shortcuts), "v.utilities = !(", "v.utilities = v.sidebar = !(", "show all")
    sc = swap(sc, "|| v.utilities);", "|| v.utilities || v.sidebar);", "show all")
    # (its "shortcut mode", open till the pointer goes onto it or the launcher closes: drawers/Controller.qml)
    return {shortcuts: sc}


def bar_menu():
    # Right-clicking the empty bar space between the workspaces and the tray (not on the dock) opens a small menu in its
    # popout style (BarMenu.qml): Task Manager (Mission Center) and the floating/tiling switch. It stays while the mouse moves near it (hovering the
    # bar would close it, there being nothing under the mouse to show): it closes 60 px up or down the bar, on leaving
    # it, on an action, another click on the bar, or a click outside Caelestia (the focus grab)
    content = insert(read("modules/bar/popouts/Content.qml"), '        Popout {\n            name: "bluetooth"', '''        Popout {
            name: "barmenu"
            sourceComponent: BarMenu {
                popouts: root.popouts
            }
        }

''')
    bar = insert(read("modules/bar/Bar.qml"), "    function checkPopout(y: real): void {\n", """    // caelestia-overlay: the right-click menu, by the click, only in the empty space between the workspaces and the
    // tray, minus the dock (one stretch without a dock, the gaps above and below it with one)
    function openMenu(y: real): void {
        const entries = Array.from({length: repeater.count}, (_, i) => repeater.itemAt(i) as EntryWrapper);
        const ws = entries.find(e => e?.entryId === "workspaces");
        const tray = entries.find(e => e?.entryId === "tray");
        const dock = entries.find(e => e?.entryId === "dock")?.item;
        if (y < (ws ? ws.y + ws.height : 0) || y > (tray ? tray.y : height))
            return;
        const dockTop = dock?.mapToItem(root, 0, 0).y;
        if (dock && y >= dockTop && y <= dockTop + dock.height)
            return;
        popouts.currentName = "barmenu";
        popouts.currentCenter = y;
        popouts.hasCurrent = true;
    }

""")
    bar = insert(bar, "    function checkPopout(y: real): void {\n", """        if (popouts.hasCurrent && popouts.currentName === "barmenu" && Math.abs(y - popouts.currentCenter) < 60)
            return; // caelestia-overlay: the menu stays while the mouse is near where it was opened
""", before=False)
    wrapper = insert(read("modules/bar/BarWrapper.qml"), "    function closeTray(): void {\n", """    function openMenu(y: real): void {
        (content.item as Bar)?.openMenu(y);
    }

""")
    # (the press opening it and a click outside closing it: drawers/, split_windows)
    files = {"modules/bar/popouts/Content.qml": content, "modules/bar/Bar.qml": bar, "modules/bar/BarWrapper.qml": wrapper}
    return files | components("modules/bar/popouts/BarMenu.qml")


def dashboard_language():
    # The dashboard's calendar and weather tab in the system language (LANG), not the date format's (LC_TIME, which
    # Qt.locale() follows), and the weather tab's heading with a 3-letter weekday like the rest. Kept on main: its Tr.locale
    # is LC_TIME's too for a LANG it has no translation for (en_GB)
    lang = 'Qt.locale((Quickshell.env("LANG") ?? "").split(".")[0])'
    imp = "import QtQuick.Layouts\n"
    cal = insert(read("modules/dashboard/dash/Calendar.qml"), imp, "import Quickshell\n", before=False)
    cal = swap_one_of(cal, ("                locale: Qt.locale()\n", "                locale: Tr.locale\n"),
                      lambda old: f"                locale: {lang}\n", "MonthGrid locale")
    weather = insert(read("modules/dashboard/WeatherTab.qml"), imp, "import Quickshell\n", before=False)
    weather = swap_one_of(weather, ('new Date().toLocaleDateString(Qt.locale(), "dddd, MMMM d")',
                                    'Tr.formatDateTime(new Date(), "dddd, MMMM d")'),
                          lambda old: f'new Date().toLocaleDateString({lang}, "ddd, MMMM d")', "weather heading date")
    day = "new Date(forecastItem.modelData.date)"
    for fmt, what in (("ddd", "forecast weekday"), ("MMM d", "forecast date")):
        weather = swap_one_of(weather, (f'{day}.toLocaleDateString(Qt.locale(), "{fmt}")', f'Tr.formatDateTime({day}, "{fmt}")'),
                              lambda old, fmt=fmt: f'{day}.toLocaleDateString({lang}, "{fmt}")', what)
    return {"modules/dashboard/dash/Calendar.qml": cal, "modules/dashboard/WeatherTab.qml": weather}


def lock_intro():
    # The lock screen comes in like the login screen, macOS-like: the password field comes down onto the screen from in
    # front of it (bigger and out of focus, as if close to you, shrinking and sharpening into place, slowing
    # gradually), then the rest in turn from the centre outward, instead of Caelestia's lock badge opening into the
    # card. Unlocking is Caelestia's as before (the card shrinks back into the badge). The motion is the login screen's
    # (caelestia-greeter/shell.qml): change both together
    surface = read("modules/lock/LockSurface.qml")
    surface = swap_block(surface, "    ParallelAnimation {\n        id: initAnim\n", """    // caelestia-overlay: element n moves while intro goes from n * 0.25 to n * 0.25 + 1 (introT: its own 0 to 1)
    property real intro: 0

    function introT(n: int): real {
        return Math.max(0, Math.min(1, intro - n * 0.25));
    }

    // No fade: it shows the moment its turn starts, fully blurred
    function fallOpacity(n: int): real {
        return introT(n) > 0 ? 1 : 0;
    }

    // Out of focus while close to you, sharpening as it comes down
    function fallBlur(n: int): real {
        return Math.pow(1 - introT(n), 3);
    }

    // From 220% down to its size: fast at first, slowing gradually all the way into place
    function fallScale(n: int): real {
        return 1 + 1.2 * Math.pow(1 - introT(n), 3);
    }

    ParallelAnimation {
        id: initAnim

        running: true

        Anim {
            target: background
            property: "opacity"
            to: 1
            type: Anim.StandardLarge
        }
        NumberAnimation {
            target: root
            property: "intro"
            to: 4 * 0.25 + 1
            duration: 500
        }
    }
""", "lock init animation", must="lockContent")
    # The card at its full size from the start, its background coming in with the password field; the badge's icon
    # hidden, upright for the unlock, which brings it back
    surface = swap(surface, "        implicitWidth: size\n",
                   "        implicitWidth: (root.screen?.height ?? 0) * Tokens.sizes.lock.heightMult * Tokens.sizes.lock.ratio\n",
                   "lock card start")
    surface = swap(surface, "        implicitHeight: size\n",
                   "        implicitHeight: (root.screen?.height ?? 0) * Tokens.sizes.lock.heightMult\n", "lock card start")
    # ...and fitted to the screen's width: sized by its height (Caelestia's 0.7 of it, 16:9), on a screen standing
    # portrait (1080 wide, 1920 tall) it came out more than twice as wide as the screen. Laid out for the height the
    # screen's width allows (the card 92% of it at most) where that's less: as on a smaller screen, its forecast and
    # columns for that size (scaled down whole, it was laid out for the oversized card: more forecast hours than on the
    # wide screen, its corners blurred). A wide screen's as it was
    n = surface.count("(root.screen?.height ?? 0)")
    if n < 4:
        raise LookupError("the lock card's sizes")
    surface = surface.replace("(root.screen?.height ?? 0)", "root.agrosHeight")
    surface = insert(surface, "    readonly property alias unlocking: unlockAnim.running\n", """    // caelestia-overlay (lock_intro): the height the card is laid out for: the screen's, or what its width allows
    readonly property real agrosHeight: Math.min(screen?.height ?? 0, (screen?.width ?? 0) * 0.92 / (lockContent.Tokens.sizes.lock.heightMult * lockContent.Tokens.sizes.lock.ratio))
""", before=False)
    # (2.6.0 shows the card unless lock.hidden)
    card = next((a for a in ("        visible: Config.lock.enabled\n", "        visible: !Config.lock.hidden\n") if a in surface), "")
    for line in ("rotation: 180", "scale: 0"):
        surface = drop_after(surface, card, line, "lock card start")
    surface = swap(surface, "            radius: parent.radius\n",
                   "            radius: lockContent.Tokens.rounding.extraLarge * 1.5\n", "lock card background")
    # (Caelestia after 2.6.0: the transparency Tokens')
    surface = swap_one_of(surface, [f"            opacity: {t}.transparency.enabled ? {t}.transparency.base : 1\n" for t in ("Colours", "Tokens")],
                          lambda old: old.replace("opacity: ", "opacity: (").replace(" : 1\n", " : 1) * root.fallOpacity(0)\n")
                          + "            scale: root.fallScale(0)\n", "lock card background")
    surface = insert(surface, "                shadowEnabled: true\n",
                     "                blurEnabled: true\n                blur: root.fallBlur(0)\n")
    icon = "            fontStyle: Tokens.font.icon.builders.extraLarge"
    surface = drop_after(surface, icon, "rotation: 180", "lock badge icon")
    surface = insert(surface, icon, "            opacity: 0\n")
    for line in ("opacity: 0", "scale: 0"):
        surface = drop_after(surface, "            lock: root\n", line, "lock content start")

    def falls(n):
        # one element's entrance, blurred through a layer while it comes in (no layer once in place)
        return (f"        opacity: root.lock.fallOpacity({n})\n        scale: root.lock.fallScale({n})\n"
                f"        layer.enabled: root.lock.introT({n}) < 1\n"
                f"        layer.effect: MultiEffect {{ blurEnabled: true; blur: root.lock.fallBlur({n}); blurMax: 48 }}\n")

    center = insert(read("modules/lock/Center.qml"), "import QtQuick\n", "import QtQuick.Effects\n", before=False)
    # (its centre column for the card's height too, not the screen's: lock.agrosHeight, above)
    center = swap(center, "Math.min(1, (lock.screen?.height ?? 1440) / 1440)", "Math.min(1, (lock.agrosHeight ?? 1440) / 1440)",
                  "the centre's scale")
    for anchor, n in (("    Clock {\n", 3), ("    StyledText {\n", 2), ("    ProfilePic {\n", 1),
                      ("    PasswordInput {\n", 0), ("    StateMessage {\n", 1)):
        center = insert(center, anchor, falls(n), before=False)
    content = insert(read("modules/lock/Content.qml"), "import QtQuick\n", "import QtQuick.Effects\n", before=False)
    for first in ("WeatherInfo", "Resources"):
        content = swap(content, f"""    ColumnLayout {{
        Layout.fillWidth: true
        spacing: Tokens.spacing.medium

        {first} {{
""", f"""    ColumnLayout {{
        Layout.fillWidth: true
        spacing: Tokens.spacing.medium
{falls(4)}
        {first} {{
""", f"lock {first} column")
    return {"modules/lock/LockSurface.qml": surface, "modules/lock/Center.qml": center, "modules/lock/Content.qml": content}


def lock_sleep():
    # Going to sleep: the screens black at once, not the lock screen coming in on them first (Caelestia locks as logind
    # says it will sleep, and the screens went off only a second later, at the sleep hook's screens-off). The lock
    # still locks then, its screens' content hidden (Hyprland draws black under a lock) till the PC wakes, shown whole
    # as the screens come back. And the keyboard after waking: the sleep's switch to a text console takes every
    # keyboard away, and Hyprland drops a change of keyboard focus while it has none (its SeatManager, "setKeyboardFocus
    # without a valid keyboard capability"), so with the lock's screens remade meanwhile typing went nowhere until a
    # click: the keyboard's state as it wakes said in the shell's log (no pointer moves to hand it over: see below)
    idle_rel = first("modules/IdleMonitors.qml", "daemons/IdleMonitors.qml")  # (main moved it)
    idle = read(idle_rel)
    # (2.6.0 asks SessionManager to lock, no lock of its own here: whether it's up from AgrosLock.secure, Lock.qml's)
    session = "SessionManager.lockRequested();" in idle
    lock_call = "SessionManager.lockRequested();" if session else "root.lock.lock.locked = true;"
    idle = swap(idle, f"""        function onAboutToSleep(): void {{
            if (GlobalConfig.general.idle.lockBeforeSleep)
                {lock_call}
        }}
""", """        function onAboutToSleep(): void {
            AgrosLock.sleeping = true; // caelestia-overlay (lock_sleep): the lock screen hidden till it wakes
            // (what plays paused: its sound not out again as the PC wakes, locked)
            for (const p of Players.list)
                if (p.isPlaying && p.canPause)
                    p.pause();
            if (GlobalConfig.general.idle.lockBeforeSleep)
                root.lock.lock.locked = true;
            // (sleep let go of once Hyprland has the screen locked, or after 4 s)
            if (root.lock.lock.secure)
                root.agrosLetGo = true;
            else
                agrosLetGoAnyway.restart();
        }

        function onResumed(): void {
            root.agrosLetGo = false;
            agrosLetGoAnyway.stop();
            console.info(`caelestia-overlay: woke, locked ${root.lock.lock.locked}, lock screens with the keyboard ${AgrosLock.keyboard}`);
            AgrosLock.sleeping = false;
        }
""".replace("root.lock.lock.locked = true;", lock_call), "the lock before sleep")
    # The PC sleeps only once the lock is up: logind waits for a delay inhibitor (systemd-inhibit, held while awake, let
    # go as it sleeps once Hyprland has confirmed the lock, WlSessionLock.secure, or after 4 s: logind waits 5 at most).
    # Without it the PC could go to sleep before the lock was drawn, and Hyprland draws the desktop under a lock till
    # it's confirmed: waking showed the desktop, unblurred, for a second. (The child: cat on the shell's pipe, gone as
    # the shell stops the process or dies itself, which takes the inhibitor with it; a loop polling for its parent had
    # started a sleep process every second)
    idle = insert(idle, "    Variants {\n", """    // caelestia-overlay (lock_sleep): sleep held till the lock is up (agrosLetGo: set as it sleeps, once it is)
    property bool agrosLetGo

    Process {
        running: GlobalConfig.general.idle.lockBeforeSleep && !root.agrosLetGo
        stdinEnabled: true
        command: ["systemd-inhibit", "--what=sleep", "--mode=delay", "--who=Caelestia", "--why=Locking the screen first",
            "cat"]
    }

    Timer {
        id: agrosLetGoAnyway

        interval: 4000
        onTriggered: root.agrosLetGo = true
    }

    Connections {
        function onSecureStateChanged(): void {
            if (AgrosLock.sleeping && root.lock.lock.secure)
                root.agrosLetGo = true;
        }

        target: root.lock.lock
    }

""")
    if session:
        idle = idle.replace("function onSecureStateChanged()", "function onSecureChanged()").replace("target: root.lock.lock\n", "target: AgrosLock\n")
        idle = idle.replace("root.lock.lock.secure", "AgrosLock.secure").replace("${root.lock.lock.locked}", "${AgrosLock.secure}")
    if "import Quickshell.Io\n" not in idle:
        idle = insert(idle, "import Quickshell\n", "import Quickshell.Io\n", before=False)
    # The lock screen opaque black under its content, never see-through: Hyprland draws the desktop under a lock till
    # it has confirmed it, and the content hidden as it sleeps (or the background still fading in) showed it
    surface = swap(read("modules/lock/LockSurface.qml"), '    color: "transparent"\n',
                   '    color: "black" // caelestia-overlay (lock_sleep): never the desktop through it\n', "the lock's colour")
    surface = insert(surface, "    contentItem.Tokens.screen: screen.name\n", """
    // caelestia-overlay (lock_sleep): hidden while the PC goes to sleep; whether this screen has the keyboard, counted
    contentItem.opacity: AgrosLock.sleeping ? 0 : 1
    readonly property bool agrosKeyboard: contentItem.Window.active
    onAgrosKeyboardChanged: {
        AgrosLock.keyboard += agrosKeyboard ? 1 : -1;
        console.info(`caelestia-overlay: lock screen on ${screen?.name} ${agrosKeyboard ? "has" : "lost"} the keyboard`);
    }
    Component.onDestruction: {
        if (agrosKeyboard)
            AgrosLock.keyboard -= 1;
    }
""", before=False)
    lock = read("modules/lock/Lock.qml")
    # (AgrosLock and its import its own too, not only split_windows': with that skipped, this still fits)
    if "import qs.services\n" not in lock:
        lock = insert(lock, "import qs.components.misc\n", "import qs.services\n", before=False)
    if session:
        lock = insert(lock, "    Pam {\n", """    // caelestia-overlay (lock_sleep): whether Hyprland has the screen locked, for IdleMonitors.qml
    Binding {
        target: AgrosLock
        property: "secure"
        value: lock.secure
    }

""")
    # (no pointer moved to hand the keyboard over after waking: those moves onto a screen still waking (the MSI) went
    # with its flip timeouts and one that didn't wake; the keyboard comes back with the session, ~3 s after waking)
    # (each key the lock gets said in the shell's log, to see when typing reached it after waking)
    pam = insert(read("modules/lock/Pam.qml"), "    function handleKey(event: KeyEvent): void {\n",
                 "        console.info(\"caelestia-overlay: a key reached the lock screen\");\n", before=False)
    return {idle_rel: idle, "modules/lock/LockSurface.qml": surface, "modules/lock/Lock.qml": lock, "modules/lock/Pam.qml": pam,
            **components("services/AgrosLock.qml")}


def lock_tidy():
    # The lock screen's boxes with their corners nested evenly in its card: each box's corner the card's less the space
    # between them, so their curves run alongside (Caelestia's were 48, 32, 28, 16 and 12 apiece inside a 42 card: the
    # weather's rounder than the card round it). And the hourly forecast as many hours as fit its box in the font in use:
    # Caelestia counted them at 51 px each, narrower than a wide font's (JetBrains Mono's "00:00"), and the row ran past
    # the box's right padding
    r1 = "Tokens.rounding.extraLarge * 1.5 - Tokens.padding.extraLargeIncreased / 2"  # (the card's, lock_intro's, less its margin)
    r2 = f"{r1} - Tokens.padding.large"  # (a box inside those, at their padding)
    out = {}
    for rel, old, new in (
            ("modules/lock/WeatherInfo.qml", "    radius: Tokens.rounding.extraExtraLarge\n", f"    radius: {r1}\n"),
            ("modules/lock/Media.qml", "    radius: Tokens.rounding.extraLarge\n", f"    radius: {r1}\n"),
            ("modules/lock/Resources.qml", "    radius: Tokens.rounding.extraLarge\n", f"    radius: {r1}\n"),
            ("modules/lock/Fetch.qml", "layout.anchors.margins\n    radius: Tokens.rounding.medium\n",
             f"layout.anchors.margins\n    radius: {r1}\n"),
            # (Caelestia after 2.6.0: the notifications' own card, the pop-ups' too: given its corners here)
            *([("modules/lock/NotifGroup.qml", "    radius: Tokens.rounding.large\n", f"    radius: {r2}\n")]
              if os.path.exists(os.path.join(src, "modules/lock/NotifGroup.qml")) else
              [("modules/lock/NotifDock.qml", "                baseSurface: 1\n            }\n",
                f"                baseSurface: 1\n                radius: {r2}\n            }}\n")]),
            ("modules/lock/weather/Forecast.qml", "    radius: Tokens.rounding.extraLargeIncreased\n", f"    radius: {r2}\n")):
        out[rel] = swap(out.get(rel) or read(rel), old, new, f"{rel}'s corners")
    content = swap(read("modules/lock/Content.qml"), """            bottomRightRadius: Tokens.rounding.extraLarge
            radius: Tokens.rounding.medium
""", f"""            radius: {r1}
""", "the notifications' box corners")
    out["modules/lock/Content.qml"] = content
    # (the forecast: an hour as wide as its widest part in this font, the temperature's shape or the time)
    f = out["modules/lock/weather/Forecast.qml"]
    f = swap(f, "Math.floor((layout.width + layout.spacing) / (Tokens.sizes.lock.forecastItemWidth + layout.spacing))",
             "Math.floor((layout.width + layout.spacing) / (root.agrosHourWidth + layout.spacing))", "the forecast's count")
    f = insert(f, "    implicitHeight: header.anchors.margins", """    // caelestia-overlay (lock_tidy): an hour's width in the font in use (Caelestia's 51 px, a narrow font's)
    readonly property real agrosHourWidth: Math.max(Tokens.sizes.lock.forecastItemWidth, agrosTemp.width + Tokens.padding.medium * 2,
        agrosTemp.height + Tokens.padding.medium * 2, agrosTime.width + Tokens.spacing.small)

    TextMetrics {
        id: agrosTemp

        font: Tokens.font.title.medium
        text: "-00°"
    }

    TextMetrics {
        id: agrosTime

        font: Tokens.font.body.medium
        text: Units.twelveHourClock ? "12PM" : "00:00"
    }

""")
    out["modules/lock/weather/Forecast.qml"] = f
    return out


def battery_suspend():
    # A critical battery hibernates where the system can, else suspends: an AgrOS install has no swap to hibernate into
    # (zram only), and there Caelestia's hibernate call did nothing after its "Hibernating in 5 seconds" (a toast) and
    # the laptop died; a system with swap to resume from (CachyOS installed before, its own swap) still hibernates, as
    # suspending there drains the battery for good. systemctl's hibernate fails at once where logind says it can't
    # (CanHibernate). The session menu's Hibernate button the same, unless set to something else in shell.json (here:
    # it reaches existing accounts, not only new ones)
    sleep = '["sh", "-c", "systemctl hibernate || systemctl suspend"]'
    rel = first("modules/BatteryMonitor.qml", "daemons/BatteryMonitor.qml")  # (main moved it)
    s = swap(read(rel), "onTriggered: SessionManager.hibernate()", f"onTriggered: Quickshell.execDetached({sleep})",
             "the hibernate call")
    if not re.search(r"^import Quickshell$", s, re.M):
        raise LookupError(f"{rel}'s Quickshell import")
    s = swap(s, 'Toaster.toast(Tr.tr("Hibernating in 5 seconds"), Tr.tr("Hibernating to prevent data loss")',
             'Toaster.toast(Tr.tr("Going to sleep in 5 seconds"), Tr.tr("Hibernating, or suspending where it can\'t, to prevent data loss")',
             "the toast")
    menu = "modules/session/Content.qml"
    # (a command that isn't one of its SessionManager's own: the button runs it as it is)
    m = swap(read(menu), "        command: Config.session.commands.hibernate\n",
             f'        command: String(Config.session.commands.hibernate) === "hibernate" ? {sleep} : Config.session.commands.hibernate\n',
             "the session menu's hibernate button")
    # Its icon a moon, as the login screen's sleep button (Caelestia's "downloading", an arrow into a circle, read as a
    # download), unless set to something else in shell.json; a line moon, as the lock and login screens' (the menu's
    # buttons draw their icons filled)
    m = swap(m, "        icon: Config.session.icons.hibernate\n",
             '        icon: String(Config.session.icons.hibernate) === "downloading" ? "bedtime" : Config.session.icons.hibernate\n'
             '        label.fill: icon === "bedtime" ? 0 : 1\n',
             "the session menu's hibernate icon")
    if "Quickshell.execDetached(command)" not in m:
        raise LookupError(f"{menu}: its buttons don't run a command of their own")
    return {rel: s, menu: m}


def power_menu():
    """The power menu top to bottom Log out, Sleep, (its picture,) Restart, Shut down; Shut down in the menu's own
    colour, the others alike (the focused one, Log out as it opens, took that colour: it read as Log out's own; the focus
    is still its rounder shape), and on Restart and Shut down a mark while an update the boot downloaded waits to install
    as they run (auto-update's /var/lib/auto-update/ready, how many: its firmware's list too)"""
    menu = "modules/session/Content.qml"
    m = read(menu)
    head = "    SessionButton {\n        id: logout\n"
    tail = "    component SessionButton: IconButton {\n"
    if m.count(head) != 1 or m.count(tail) != 1:
        raise LookupError("the session menu's buttons")
    a, b = m.index(head), m.index(tail)
    # (its buttons and picture, each a block of the Column's: by its id, the picture by its type)
    blocks, cur = {}, []
    for line in m[a:b].splitlines(True):
        cur.append(line)
        if line == "    }\n":
            text = "".join(cur).strip("\n") + "\n"
            ident = re.search(r"^        id: (\w+)$", text, re.M)
            # (the picture: an AnimatedImage, or main's Loader of one, left out when no GIF is set)
            gif = text.startswith("    AnimatedImage {") or (text.startswith("    Loader {") and "sourceComponent: AnimatedImage {" in text)
            key = ident.group(1) if ident else ("gif" if gif else None)
            if key is None or key in blocks:
                raise LookupError(f"the session menu's blocks: {text.splitlines()[0]}")
            blocks[key] = text
            cur = []
    if set(blocks) != {"logout", "shutdown", "hibernate", "reboot", "gif"} or "".join(cur).strip():
        raise LookupError(f"the session menu's buttons: {sorted(blocks)}")
    order = [("logout", None, "hibernate", ""), ("hibernate", "logout", "reboot", ""),
             ("reboot", "hibernate", "shutdown", "        updates: root.updateReady\n"),
             ("shutdown", "reboot", None, "        accent: true\n        updates: root.updateReady\n")]
    out = []
    for key, up, down, extra in order:
        text = re.sub(r"^        KeyNavigation\.(up|down): \w+\n", "", blocks[key], flags=re.M)
        nav = (f"        KeyNavigation.up: {up}\n" if up else "") + (f"        KeyNavigation.down: {down}\n" if down else "")
        text = text.replace("\n\n    }\n", "\n    }\n")
        text = text[:-len("    }\n")].rstrip("\n") + "\n" + extra + ("\n" + nav if nav else "") + "    }\n"
        out.append(text)
        if key == "hibernate":
            out.append(blocks["gif"])
    m = m[:a] + "\n".join(out) + "\n" + m[b:]
    m = swap(m, """        inactiveColour: activeFocus ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer
        inactiveOnColour: activeFocus ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
""", """        // caelestia-overlay: the menu's own colour Shut down's alone, not the focused one's
        inactiveColour: accent ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer
        inactiveOnColour: accent ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
""", "the session buttons' colours")
    m = swap(m, "        required property list<string> command\n", """        required property list<string> command
        // caelestia-overlay: the menu's own colour (Shut down's), and the mark of an update installing as it runs
        property bool accent
        property bool updates

        // (with an update waiting, its top right corner cut away as a square, rounded like its corners, and the update's
        // mark in that space, filled like the icons. Its colour and its hover and press layer
        // have that outline; its icon doesn't change)
        readonly property real notch: width * 0.32
        readonly property color fillColour: disabled ? disabledColour : internalChecked ? activeColour : inactiveColour

        color: updates ? "transparent" : fillColour
        stateLayer.layer.enabled: updates
        stateLayer.layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: notchMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }

        NotchShape {
            anchors.fill: parent
            z: -1
            visible: button.updates
            fill: button.fillColour
            cornerRadius: button.radius
            notch: button.notch
        }

        NotchShape {
            id: notchMask

            anchors.fill: parent
            visible: false
            layer.enabled: true
            fill: "white"
            cornerRadius: button.radius
            notch: button.notch
        }

        MaterialIcon {
            visible: button.updates
            x: button.width - button.notch * 0.35 - width / 2
            y: button.notch * 0.35 - height / 2
            text: "download"
            color: Colours.palette.m3onSurface
            fill: 1
            // (its glyph as wide as the cut, a little past the button's edges, to read; drawn as thick as the icons: a
            // font's pixels, its points at 96 dpi)
            fontStyle: Qt.font({ pointSize: button.notch * 0.75 })
        }
""", "the session buttons' update notch")
    m = swap(m, "    spacing: Tokens.spacing.large\n", """    spacing: Tokens.spacing.large

    // caelestia-overlay: an update the boot downloaded waits to install at the next restart or shut down (auto-update's
    // count, or its firmware's list): looked at again every half minute (the file comes only once the download's done)
    property bool updateReady: packagesReady || firmwareReady
    property bool packagesReady
    property bool firmwareReady

    FileView {
        id: readyFile

        path: "/var/lib/auto-update/ready"
        printErrors: false
        onLoaded: root.packagesReady = parseInt(text()) > 0
        onLoadFailed: root.packagesReady = false
    }

    FileView {
        id: firmwareFile

        path: "/var/lib/auto-update/firmware"
        printErrors: false
        onLoaded: root.firmwareReady = text().trim() !== ""
        onLoadFailed: root.firmwareReady = false
    }

    Timer {
        running: true
        repeat: true
        triggeredOnStart: true
        interval: 30000
        onTriggered: {
            readyFile.reload();
            firmwareFile.reload();
        }
    }
""", "the session menu's update state")
    m = insert(m, "import Quickshell\n", "import Quickshell.Io\n", before=False)
    m = insert(m, "import QtQuick\n", "import QtQuick.Effects\nimport QtQuick.Shapes\n", before=False)
    m = insert(m, "    component SessionButton: IconButton {\n", """    // A button's outline with its top right corner cut away as a square (SessionButton's, with an update waiting): the
    // other three corners round (cornerRadius), the square (notch, its side) with its inner corner rounded like them
    // and its two outer ends a little (fillet)
    component NotchShape: Shape {
        id: outline

        property color fill
        property real cornerRadius
        property real notch
        // (the square's inner corner rounded like the button's own, its two outer ends a little)
        readonly property real inner: Math.min(cornerRadius, notch / 2)
        readonly property real fillet: Math.min(cornerRadius, notch) / 3

        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: outline.fill
            strokeColor: "transparent"
            startX: outline.cornerRadius
            startY: 0

            PathLine { x: outline.width - outline.notch - outline.fillet; y: 0 }
            PathArc { x: outline.width - outline.notch; y: outline.fillet; radiusX: outline.fillet; radiusY: outline.fillet }
            PathLine { x: outline.width - outline.notch; y: outline.notch - outline.inner }
            PathArc { x: outline.width - outline.notch + outline.inner; y: outline.notch; radiusX: outline.inner; radiusY: outline.inner; direction: PathArc.Counterclockwise }
            PathLine { x: outline.width - outline.fillet; y: outline.notch }
            PathArc { x: outline.width; y: outline.notch + outline.fillet; radiusX: outline.fillet; radiusY: outline.fillet }
            PathLine { x: outline.width; y: outline.height - outline.cornerRadius }
            PathArc { x: outline.width - outline.cornerRadius; y: outline.height; radiusX: outline.cornerRadius; radiusY: outline.cornerRadius }
            PathLine { x: outline.cornerRadius; y: outline.height }
            PathArc { x: 0; y: outline.height - outline.cornerRadius; radiusX: outline.cornerRadius; radiusY: outline.cornerRadius }
            PathLine { x: 0; y: outline.cornerRadius }
            PathArc { x: outline.cornerRadius; y: 0; radiusX: outline.cornerRadius; radiusY: outline.cornerRadius }
        }
    }

""")
    return {menu: m}


def osd_quiet_start():
    # No volume popup unless you changed the volume: not when the shell starts (login, caelestia-restart; changes in
    # its first 3 s are ignored), and not when the sound device changes or comes up: at login the sound system can
    # start after the shell, its output appearing then (and a headset connecting later) counted as a volume change
    rel = "modules/osd/Wrapper.qml"
    s = swap(read(rel), """    function show(): void {
        screenState.osd = true;""", """    property bool started
    // Bound, so a device change is seen when it happens (the volume may not change with it: same level on both)
    readonly property string devices: `${Audio.sink?.id}:${Audio.sink?.ready}:${Audio.source?.id}:${Audio.source?.ready}`

    onDevicesChanged: {
        seen = devices; // noted here too: with no volume change after it, the next real press would count as the change
        quiet.restart();
    }

    Timer {
        running: true
        interval: 3000
        onTriggered: {
            root.seen = root.devices;
            root.started = true;
        }
    }

    // The volume "changes" that come with a device change, right after it
    Timer {
        id: quiet

        interval: 500
    }

    // The devices the last volume change came with (set, not bound): the volume can change before onDevicesChanged
    property string seen

    function show(): void {
        if (devices !== seen) {
            seen = devices;
            quiet.restart();
        }
        if (!started || quiet.running)
            return;
        screenState.osd = true;""", "osd show()")
    # ...nor when the screen's brightness is first read: over DDC (an external screen) that takes several seconds, past
    # the 3 s above, and the 0 it starts at "changing" to the real level showed the popup at every start
    # (its body alone, not its head: internal_brightness puts a line before it)
    s = swap(s, """            root.show();
            root.brightness = root.monitor?.brightness ?? 0;
        }
""", """            if (root.brightnessRead)
                root.show();
            root.brightnessRead = true;
            root.brightness = root.monitor?.brightness ?? 0;
        }

        // Read again over DDC once the screen's DDC bus is found (after a first read through the backlight)
        function onBusNumChanged(): void {
            root.brightnessRead = false;
            ddcRead.restart();
        }
""", "osd brightness")
    s = swap(s, "    property bool started\n", """    property bool started
    // The screen's brightness has been read once (a changed screen is read again)
    property bool brightnessRead
    onMonitorChanged: brightnessRead = false
    // The DDC read can bring the value already shown (no change to see): counted as read once it's had time (~5 s)
    Timer {
        id: ddcRead

        interval: 10000
        onTriggered: root.brightnessRead = true
    }
""", "osd started")
    return {rel: s}


def face_quiet():
    # The account picture (~/.face) only asked for once it's there: Caelestia warned "Source file does not exist" each
    # time the dashboard or lock screen showed without one. Looked for when they're made and after picking one
    check = """    // caelestia-overlay: ~/.face only once it's there (face_quiet)
    property bool hasFace

    Process {
        id: faceCheck

        running: true
        command: ["test", "-e", `${Paths.home}/.face`]
        onExited: code => root.hasFace = code === 0
    }

"""
    faces = ("path: `${Paths.home}/.face`", "source: `${Paths.home}/.face`")
    files = {}
    for rel, anchor in (("modules/dashboard/dash/User.qml", "    property color pfpFallbackColour"),
                        ("modules/lock/center/ProfilePic.qml", "    implicitWidth: Math.round(centerWidth * 0.7)")):
        s = insert(read(rel), "import QtQuick\n", "import Quickshell.Io\n", before=False)
        s = insert(s, anchor, check)
        files[rel] = swap_one_of(s, faces, lambda old: old.replace("`${Paths.home}/.face`", 'root.hasFace ? `${Paths.home}/.face` : ""'),
                                 f"{rel} picture")
    files["modules/dashboard/dash/User.qml"] = insert(files["modules/dashboard/dash/User.qml"], check, """    Connections {
        target: root.facePicker

        function onAccepted(): void {
            faceCheck.running = true; // after the dashboard's own handler has copied it
        }
    }

""", before=False)
    return files


def lock_power():
    # Sleep, restart and power off on the lock screen, bottom right like the login screen's (caelestia-greeter/shell.qml):
    # round buttons over the dimmed wallpaper, fading in and out with the lock's content. Kept on main: its
    # lock.enableSessionControls shows logout/shutdown/hibernate/reboot only while hovering the resources card
    rel = "modules/lock/LockSurface.qml"
    s = read(rel)
    s = insert(s, "import QtQuick\n", "import QtQuick.Layouts\nimport Quickshell\n", before=False)
    s = append_block(s, """
    // caelestia-overlay: power buttons
    RowLayout {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.extraLargeIncreased
        spacing: Tokens.spacing.medium
        opacity: content.opacity
        visible: Config.lock.enabled

        Repeater {
            model: [["bedtime", "suspend"], ["restart_alt", "reboot"], ["power_settings_new", "poweroff"]]

            StyledRect {
                id: powerBtn

                required property var modelData

                implicitWidth: 52
                implicitHeight: 52
                radius: Tokens.rounding.full
                color: Qt.alpha(Colours.palette.m3surfaceContainer, 0.82)

                StateLayer {
                    radius: parent.radius
                    onClicked: Quickshell.execDetached(["systemctl", powerBtn.modelData[1]])
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    text: powerBtn.modelData[0]
                    fill: 0 // (line icons: the sleep moon as the power menu's and the login screen's)
                    color: Colours.palette.m3onSurface
                    fontStyle: Tokens.font.icon.builders.large.build()
                }
            }
        }
    }
}
""")
    return {rel: s}


def clock_digits():
    # Bar clock: the hour above the minutes digit by digit ("21" over "22": the 2s one above the other). Caelestia
    # stretches each line to the same width through the font's width axis, and the font's same-width digits (tnum)
    # draw a wider 1. Instead each digit, as drawn normally, sits centred in a slot as wide as the widest digit
    rel = "modules/bar/components/Clock.qml"
    s = swap_block(read(rel), "    function fontFor(", """    function fontFor(text: string, metricWidth: int): font {
        return root.font.build();
    }

    // caelestia-overlay: the digits' slots (Digits below)
    FontMetrics {
        id: digitMetrics

        font: root.font.build()
    }
    // (reading the font first: the binding then follows a font change, which advanceWidth() alone doesn't tell it)
    readonly property real digitWidth: (digitMetrics.font, Math.max(...[..."0123456789"].map(c => digitMetrics.advanceWidth(c))))

    component Digits: Row {
        id: digits

        property string text

        Repeater {
            model: digits.text.split("")

            StyledText {
                required property string modelData

                width: root.digitWidth
                horizontalAlignment: Text.AlignHCenter
                text: modelData
                font: root.font.build()
                color: root.colour
            }
        }
    }
""", "clock font")
    for what, extra in (("hour", ""), ("minute", "            Layout.topMargin: -parent.spacing - 4\n")):
        head = f"            text: Time.{what}Str\n            font: root.fontFor("
        # The line's StyledText (from its first line, found by its text) becomes Digits
        i = s.index(head) if s.count(head) == 1 else -1
        block_start = s.rfind("        StyledText {\n", 0, i) if i >= 0 else -1
        if block_start < 0 or s[block_start:i].count("\n") > 3:
            raise LookupError(f"clock {what}")
        s = swap_block(s[:block_start] + "@@" + s[block_start + 8:], "@@StyledText {\n", f"""        Digits {{
{extra}            Layout.alignment: Qt.AlignHCenter
            text: Time.{what}Str
        }}
""", f"clock {what}", must=f"Time.{what}Str")
    # The seconds (when shown) the same way
    s = swap_block(s, "            sourceComponent: StyledText {\n                text: Time.format(\"ss\")\n",
                   """            sourceComponent: Digits {
                text: Time.format("ss")
            }
""", "clock seconds")
    return {rel: s}


def clock_calendar():
    # Hovering the bar's clock shows the month's calendar in a popout (ClockCalendar.qml: the dashboard's calendar), as
    # on Windows; the workspace previews' popout pattern (Bar.qml picks, Content.qml shows it)
    content = insert(read("modules/bar/popouts/Content.qml"), '        Popout {\n            name: "bluetooth"', '''        Popout {
            name: "calendar"
            sourceComponent: ClockCalendar {}
        }

''')
    bar = insert(read("modules/bar/Bar.qml"), '        } else if (id === "activeWindow"', """        } else if (id === "clock") {
            // caelestia-overlay: the month's calendar (ClockCalendar.qml)
            popouts.currentName = "calendar";
            popouts.currentCenter = (ch.item as Item).mapToItem(root, 0, (ch.item as Item).implicitHeight / 2).y ?? 0;
            popouts.hasCurrent = true;
""")
    return {"modules/bar/popouts/Content.qml": content, "modules/bar/Bar.qml": bar,
            **components("modules/bar/popouts/ClockCalendar.qml")}


def workspace_preview():
    # Hovering a workspace on the bar shows a preview of it in a popout (WorkspacePreview.qml): its windows, live, where
    # they are on its screen. Only workspaces with windows; the dock's popout pattern (Bar.qml picks, PopoutState
    # carries which, Content.qml shows it)
    state = insert(read("modules/bar/popouts/PopoutState.qml"), "    property bool hasCurrent\n",
                   "    property int previewWs // caelestia-overlay: the workspace the preview popout shows\n", before=False)
    wrapper = insert(read("modules/bar/popouts/Wrapper.qml"), "    property alias hasCurrent: popoutState.hasCurrent\n",
                     "    property alias previewWs: popoutState.previewWs\n", before=False)
    content = insert(read("modules/bar/popouts/Content.qml"), '        Popout {\n            name: "bluetooth"', '''        Popout {
            name: "wspreview"
            sourceComponent: WorkspacePreview {
                popouts: root.popouts
            }
        }

''')
    bar = insert(read("modules/bar/Bar.qml"), '        } else if (id === "activeWindow"', """        } else if (id === "workspaces") {
            // caelestia-overlay: the hovered workspace's preview, if it has windows
            // The one whose top is the nearest above the mouse (the list's items report no height)
            const wsItem = ((ch.item as Item)?.workspaces ?? []).filter(w => w && root.mapToItem(w, 0, y).y >= 0) // qmllint disable missing-property
                .sort((a, b) => root.mapToItem(a, 0, y).y - root.mapToItem(b, 0, y).y)[0];
            if (wsItem && Hypr.workspaces.values.some(w => w.id === Number(wsItem.ws) && w.toplevels.values.some(t => t.lastIpcObject?.mapped))) {
                popouts.previewWs = wsItem.ws;
                popouts.currentName = "wspreview";
                popouts.currentCenter = y;
                popouts.hasCurrent = true;
            } else {
                popouts.hasCurrent = false;
            }
""")
    return {"modules/bar/popouts/PopoutState.qml": state, "modules/bar/popouts/Wrapper.qml": wrapper,
            "modules/bar/popouts/Content.qml": content, "modules/bar/Bar.qml": bar,
            **components("modules/bar/popouts/WorkspacePreview.qml", "services/AgrosHdr.qml",
                         "services/HdrPreview.qml", "services/hdr-preview.frag.qsb", "services/DotsSettings.qml")}


def snap_preview():
    # Where a dragged window snaps if let go now (AgrOS's window snapping: ~/.config/caelestia/user/windows.lua), drawn
    # as on Windows: SnapPreview.qml in the drawers' window, told by WindowDrag.qml (Hyprland's custom events)
    # (put in the shell by drawers/, split_windows)
    return components("services/WindowDrag.qml", "modules/drawers/SnapPreview.qml")


def edge_triggers():
    # The panels that open on hover (dashboard, Super menu, notification sidebar, volume, utilities) open only from the
    # screen's very edge (its last few pixels, edgePx), not the border's whole width (on an empty workspace, a band 80 px
    # deep); not while a mouse button is held or a window is being dragged (WindowDrag.qml: a window dragged to the top
    # to maximise it opened the dashboard). Once open, one stays open while the pointer is over it, as before. On a side
    # with another screen beyond (sideShared), the old band: there the pointer goes on across, the edge hard to stop on.
    # The bar's popouts on hover (the dock's, a workspace's preview...) not while a window is dragged over the bar either
    # (one dragged to the left edge to snap it opened the dock's popout, still open after it was let go): the bar then
    # as if the pointer were off it, an open popout closed
    # (all in drawers/Controller.qml, split_windows: the service it reads)
    return components("services/WindowDrag.qml")


def screens_followed():
    # A screen's monitor looked up again when Hyprland's list of them changes (a screen rotated, its mode or scale
    # changed): Caelestia's lookup is a function call, which QML only re-runs for the properties read inside it, so a
    # screen rebuilt before Hyprland's list had its monitor kept none. Its bar then had no workspaces and the
    # special-workspace look (no monitor read as one being open: undefined isn't "")
    hypr = "services/Hypr.qml"
    h = swap(read(hypr), """    function monitorFor(screen: ShellScreen): HyprlandMonitor {
        return Hyprland.monitorFor(screen);
""", """    function monitorFor(screen: ShellScreen): HyprlandMonitor {
        const m = Hyprland.monitorFor(screen); // (first: it may add to the list read below, a binding loop each start)
        Hyprland.monitors.values; // (read: a binding calling this runs again when the monitors change)
        return m;
""", "Hypr.monitorFor")
    rel = "modules/bar/components/workspaces/Workspaces.qml"
    w = read(rel)
    # (Caelestia's main asks its Hypr service's specialWorkspaceFor, which reads no monitor as none open already: left
    # as it is. Its text matched without the service's name: what the overlay itself uses, tests/caelestia-overlay.sh
    # checks the installed Caelestia has, and 2.5.0 has no such function)
    if "readonly property bool onSpecial: !!" in w and ".specialWorkspaceFor(monitor)\n" in w:
        return {hypr: h}
    w = swap(w, 'readonly property bool onSpecial: monitor?.lastIpcObject.specialWorkspace?.name !== ""',
             'readonly property bool onSpecial: (monitor?.lastIpcObject.specialWorkspace?.name ?? "") !== ""',
             "the bar's special workspace check")
    return {hypr: h, rel: w}


def screen_wallpapers():
    # A wallpaper of its own for a screen, set in the Settings app (Look, Wallpaper: screens.<its description>.wallpaper
    # in ~/.config/dots/settings.json, read here as it changes); the others show Caelestia's (whose colours follow it)
    bg = "modules/background/Background.qml"
    if not os.path.exists(os.path.join(src, "modules/background/Wallpaper.qml")):
        # (Caelestia after 2.6.0 draws it with WallpaperImpl right there, its source Caelestia's unless given one)
        b = swap(read(bg), "                sourceComponent: WallpaperImpl {\n", """                sourceComponent: WallpaperImpl {
                    // caelestia-overlay: this screen's own wallpaper, if the Settings app has one for it (screen_wallpapers)
                    readonly property string own: DotsSettings.values[`screens.${Hypr.monitorFor(win.screen)?.description ?? ""}.wallpaper`] ?? ""

                    source: typeof own === "string" && own !== "" ? own : Wallpapers.current
""", "the background's wallpaper")
        return {bg: b, **components("services/DotsSettings.qml")}
    # (2.6.0 gives it its screen itself, and its Wallpaper.qml has it and Quickshell's import)
    b = swap_one_of(read(bg), ("                sourceComponent: Wallpaper {}\n",
                               "                sourceComponent: Wallpaper {\n                    screen: win.screen\n"),
                    lambda old: old if "screen:" in old else
                    "                sourceComponent: Wallpaper {\n                    screen: win.modelData\n                }\n",
                    "the background's wallpaper")
    rel = "modules/background/Wallpaper.qml"
    w = read(rel)
    if "import Quickshell\n" not in w:
        w = swap(w, "import QtQuick\n", "import QtQuick\nimport Quickshell\n", "its imports")
    screen = "" if "    required property ShellScreen screen\n" in w else "    property ShellScreen screen\n"  # (2.6.0's own)
    # (Caelestia's main draws it with WallpaperImpl, whose own source follows Caelestia's: given this one)
    if "    property string source: Wallpapers.current\n" not in w and "    WallpaperImpl {\n        id: impl\n" in w:
        w = swap(w, "    WallpaperImpl {\n        id: impl\n", "    WallpaperImpl {\n        id: impl\n\n"
                 "        source: root.source // caelestia-overlay: this screen's own (screen_wallpapers)\n", "its picture")
        w = insert(w, "    property bool completed\n", "    property string source: Wallpapers.current\n")
    w = swap(w, "    property string source: Wallpapers.current\n", """    // caelestia-overlay: this screen's own wallpaper, if the Settings app has one for it
    property ShellScreen screen
    readonly property string own: DotsSettings.values[`screens.${Hypr.monitorFor(screen)?.description ?? ""}.wallpaper`] ?? ""
    property string source: typeof own === "string" && own !== "" ? own : Wallpapers.current
""".replace("    property ShellScreen screen\n", screen), "its source")
    return {bg: b, rel: w, **components("services/DotsSettings.qml")}


def wallpaper_in_borders():
    # The wallpaper inside Caelestia's frame (the bar on the left, its border round the rest), not under it; and as the
    # frame comes in when the shell starts, the whole screen first, pushed in by the bar as it grows (kept clear of the
    # frame's exclusive zones, the background window left a black band where the bar would be until it was there).
    # The picture laid out at the frame's size (read once at that size, not again on every frame of the bar's growth),
    # drawn wider to the bar's edge while that moves. The visualiser and the desktop clock as Caelestia has them
    bg = "modules/background/Background.qml"
    b = swap(read(bg), """            Loader {
                id: wallpaper

                asynchronous: true

                anchors.fill: parent
""", """            Loader {
                id: wallpaper

                // caelestia-overlay: in the frame (the bar's exclusive zone, the border's), to the bar's edge as it moves
                // (where ExclusionMode.Normal put it before: the desktop widgets, ~/.config/quickshell/widgets, look for
                // those words in this file to line up with the wallpaper in the frame, not with the whole screen)
                readonly property var bar: ShellState.componentsFor(win.modelData)?.bar ?? null
                readonly property real frame: bar ? Config.border.thickness : 0
                readonly property real edge: bar?.width ?? 0

                asynchronous: true

                anchors.fill: parent
                anchors.leftMargin: bar?.exclusiveZone ?? 0
                anchors.topMargin: frame
                anchors.rightMargin: frame
                anchors.bottomMargin: frame
                transform: [
                    Scale {
                        xScale: wallpaper.width > 0 ? (win.width - wallpaper.frame - wallpaper.edge) / wallpaper.width : 1
                    },
                    Translate {
                        x: wallpaper.edge - wallpaper.anchors.leftMargin
                    }
                ]
""", "the wallpaper's place")
    return {bg: b}


def lock_main_screen():
    # The lock screen's background each screen's own wallpaper, as the desktop's. (Its card, the password field, on
    # every screen, as Caelestia has it: on the main screen alone, a main screen that didn't wake or was unplugged left
    # no password field to unlock with on the one that showed)
    rel = "modules/lock/LockSurface.qml"
    s = read(rel)
    s = swap(s, "import Quickshell.Wayland\n", "import Quickshell.Wayland\nimport Quickshell.Hyprland\n", "its imports")
    # (and each screen its own wallpaper, as the desktop's: screen_wallpapers. Caelestia's CachingImage { path: }, its
    # main's Visual { source: }: whichever it is, its Wallpapers.current)
    head = "        id: wallpaperBackground\n"
    if s.count(head) != 1:
        raise LookupError("the lock's wallpaper")
    start = s.index(head)
    end = s.index("\n    }\n", start)
    if s.count("Wallpapers.current", start, end) != 1:
        raise LookupError("the lock's wallpaper")
    s = s[:start] + s[start:end].replace("Wallpapers.current", "root.screenWallpaper") + s[end:]
    s = insert(s, "    readonly property alias unlocking: unlockAnim.running\n", """    // (this screen's own wallpaper, if the Settings app has one for it: as the desktop's)
    readonly property string screenWallpaper: {
        const own = DotsSettings.values[`screens.${Hyprland.monitorFor(screen)?.description ?? ""}.wallpaper`] ?? "";
        return typeof own === "string" && own ? own : Wallpapers.current;
    }

""")
    return {rel: s, **components("services/DotsSettings.qml")}


def bar_gaps():
    # The bar's popout kept while the pointer crosses a gap between two of its entries: Caelestia closed it there and
    # the next entry's opened anew (the clock's calendar closed on the way down to the status icons under it)
    bar = swap(read("modules/bar/Bar.qml"), """        if (!ch) {
            popouts.hasCurrent = false;
            return;
        }
""", """        // caelestia-overlay: in a gap between two entries, the popout as it was (going from one entry to the next, it
        // closed there and the next one's opened anew); off the bar sideways, the drawers close it
        if (!ch)
            return;
""", "bar gaps")
    return {"modules/bar/Bar.qml": bar}


def tray_over_dock():
    # The tray, opened, grows from its end over what's before it in the bar (the dock), on top of it (the bar's colour
    # behind it), its place in the bar the closed tray's: Caelestia's grew in the bar's layout, the dock shrinking to
    # make room. The bar's hit tests (its popouts, the click that closes the tray, the right-click menu's span) find
    # the open tray where it reaches
    bar = read("modules/bar/Bar.qml")
    bar = swap(bar, """            DelegateChoice {
                roleValue: "tray"
                delegate: EntryWrapper {
                    Tray {
""", """            DelegateChoice {
                roleValue: "tray"
                delegate: EntryWrapper {
                    // caelestia-overlay (tray_over_dock): the closed tray's room; opened, over what's before it
                    z: 1
                    Layout.preferredHeight: trayItem.closedHeight

                    Tray {
                        id: trayItem

                        anchors.bottom: parent?.bottom
""", "the tray's entry")
    bar = swap(bar, """        return (childAt(width / 2, y) as EntryWrapper)?.entryId === "tray";
""", """        return entryAt(y)?.entryId === "tray";
""", "the tray's click test")
    # (the popouts' and the scroll's)
    old = "        const ch = childAt(width / 2, y) as EntryWrapper;\n"
    if not bar.count(old):
        raise LookupError("the popouts' entry test")
    bar = bar.replace(old, "        const ch = entryAt(y);\n")
    bar = swap(bar, """                const index = Math.floor(((y - top - tray.padding * 2 + tray.spacing) / tray.layout.implicitHeight) * tray.items.count);
""", """                // caelestia-overlay (tray_over_dock): the icon under the pointer, each with half the gap to the next (an
                // estimate from the tray's padding and spacing had them shifted along the bar, an icon's menu opening
                // past it, the last one's over the open/close arrow)
                const index = [...Array(tray.items.count).keys()].findIndex(i => {
                    const it = tray.items.itemAt(i);
                    const at = it ? it.mapToItem(root, 0, 0).y : NaN;
                    return y >= at - tray.layout.spacing / 2 && y < at + it.height + tray.layout.spacing / 2;
                });
""", "the tray's item test")
    bar = swap(bar, """        if (y < (ws ? ws.y + ws.height : 0) || y > (tray ? tray.y : height))
""", """        if (y < (ws ? ws.y + ws.height : 0) || y > (tray ? tray.y + (tray.item?.y ?? 0) : height))
""", "the bar menu's span")
    bar = insert(bar, "    function checkPopout(y: real): void {\n", """    // caelestia-overlay (tray_over_dock): the entry at y, the open tray first where it reaches over the one before it
    function entryAt(y: real): EntryWrapper {
        for (let i = 0; i < repeater.count; i++) {
            const e = repeater.itemAt(i) as EntryWrapper;
            if (e?.entryId === "tray" && e.item && y >= e.y + e.item.y && y <= e.y + e.item.y + e.item.height)
                return e;
        }
        return childAt(width / 2, y) as EntryWrapper;
    }

""")
    tray = read("modules/bar/components/Tray.qml")
    tray = insert(tray, "    clip: true\n", """    // caelestia-overlay (tray_over_dock): its height closed, its room in the bar open or not
    readonly property real closedHeight: Config.bar.tray.compact ? Math.max(Config.bar.tray.background ? width : 0, expandIcon.implicitHeight + (Config.bar.tray.background ? Tokens.padding.extraSmall + Tokens.padding.medium : Tokens.padding.small)) : nonAnimHeight

""")
    # Open, the bar's own colour behind it (what it covers hidden, the tray itself not set apart: grey, AMOLED's black),
    # the dock's padding at its ends. (2.7.0 writes the colour as a ternary instead of Qt.alpha's, the same colour)
    tray = swap_one_of(tray, [
        """    color: Qt.alpha(Colours.tPalette.m3surfaceContainer, (Config.bar.tray.background && items.count > 0) ? Colours.tPalette.m3surfaceContainer.a : 0)
""",
        """    color: Config.bar.tray.background && items.count > 0 ? Colours.tPalette.m3surfaceContainer : Qt.alpha(Colours.tPalette.m3surfaceContainer, 0)
""",
    ], lambda old: """    // caelestia-overlay (tray_over_dock): open, the bar's colour behind it; closed with no background of its own, that
    // colour see-through (not the container's grey: opening and closing, the colour passed through a grey, a lighter
    // box round the icons for a moment)
    color: expanded && Config.bar.tray.compact ? Colours.tPalette.m3surface : Config.bar.tray.background && items.count > 0 ? Colours.tPalette.m3surfaceContainer : Qt.alpha(Colours.tPalette.m3surface, 0)
""", "the tray's colour")
    tray = swap(tray, "    readonly property int padding: Config.bar.tray.background ? Tokens.padding.medium : Tokens.padding.extraSmall\n",
                "    readonly property int padding: Config.bar.tray.background ? Tokens.padding.medium : expanded ? Tokens.padding.large : Tokens.padding.small // caelestia-overlay: the dock's, more before the first icon open\n",
                "the tray's padding")
    return {"modules/bar/Bar.qml": bar, "modules/bar/components/Tray.qml": tray}


def split_windows():
    # Each screen's shell in four windows instead of Caelestia's one full-screen one (drawers/*.qml, whole files over
    # modules/drawers/): the left one (the bar and its popouts), the right one (sidebar, session, OSD, notifications,
    # utilities, toasts), the top one (dashboard) and the bottom one (launcher). Caelestia redrew the whole screen, in the
    # shell and in Hyprland (with the blur under it), every frame of every animation: a panel sliding in now redraws its
    # own window. Made from the drawers files as the features before this one leave them (their changes are in
    # drawers/), so it needs them all on (NEEDS_ALL), and those files exactly as they were then (SPLIT_INPUTS, their fingerprint):
    # Caelestia's changed, or a feature's patch to them, and this one is skipped (the shell as before, one window) until
    # drawers/ is made again from the new ones
    inputs = hashlib.sha256("".join(read(f"modules/drawers/{n}") for n in SPLIT_READS).encode()).hexdigest()
    if inputs not in SPLIT_INPUTS:
        raise LookupError(f"the drawers files changed since drawers/ was made from them (now {inputs})")
    out = {f"modules/drawers/{n}": own(f"drawers/{n}") for n in sorted(os.listdir(os.path.join(here, "drawers")))
           if n.endswith(".qml")}
    # Main's game mode (its state in Caelestia.State, not the GameMode service of 2.5.0): the border square while it
    # squares windows (Caelestia #2240), as its own ContentWindow has it
    part = "modules/drawers/PartWindow.qml"
    if not palette_has_shadow():  # 2.7.0: no shadow colour, "black" instead (PartWindow.qml's shadow)
        out[part] = out[part].replace("Colours.palette.m3shadow", '"black"')
    if "RuntimeState.gameMode" in read("modules/drawers/ContentWindow.qml"):
        out[part] = swap(out[part], "import Caelestia.Config\n", "import Caelestia.Config\nimport Caelestia.State\n",
                         "the part window's imports")
        out[part] = swap(out[part], "roundingScale: 1 - fsTransitionProg",
                         'roundingScale: (RuntimeState.gameMode && GlobalConfig.utilities.gameMode.options["decoration:rounding"] === 0'
                         " ? 0 : 1) * (1 - fsTransitionProg)", "the part window's rounding")
    # 2.6.0's switches for opening the OSD and the utilities panel on hover (osd/utilities.showOnHover), as its
    # Interactions.qml reads them
    if "Config.osd.showOnHover" in read("modules/drawers/Interactions.qml"):
        ctl = "modules/drawers/Controller.qml"
        out[ctl] = swap(out[ctl], """    readonly property bool osdShowOnHover: true
    readonly property bool utilitiesShowOnHover: true
""", """    readonly property bool osdShowOnHover: config?.osd.showOnHover ?? true
    readonly property bool utilitiesShowOnHover: config?.utilities.showOnHover ?? true
""", "the controller's hover switches")
    # 2.7.0's Notifications.Wrapper requires fullscreen (its popups' place over a fullscreen window), as Caelestia's
    # Panels takes it from ContentWindow's hasFullscreen: the windows' own hasFullscreen, through PanelsRight.qml and
    # PanelsLeft.qml (the bar along the top or bottom's notifications are the left window's)
    if "required property bool fullscreen" in read("modules/notifications/Wrapper.qml"):
        for rel in ("modules/drawers/PanelsRight.qml", "modules/drawers/PanelsLeft.qml"):
            out[rel] = swap(out[rel], "    required property real borderThickness\n",
                            "    required property real borderThickness\n    // A fullscreen window on the screen (Caelestia's Panels, for Notifications.Wrapper)\n    required property bool fullscreen\n",
                            f"the {rel.split('/')[-1]} fullscreen")
        out["modules/drawers/PanelsRight.qml"] = swap(out["modules/drawers/PanelsRight.qml"],
            '        screenState: root.screenState\n        height: root.away === "notifs" ? 0 : implicitHeight',
            '        screenState: root.screenState\n        fullscreen: root.fullscreen\n        height: root.away === "notifs" ? 0 : implicitHeight',
            "PanelsRight's fullscreen")
        out["modules/drawers/PanelsLeft.qml"] = swap(out["modules/drawers/PanelsLeft.qml"],
            "                screenState: root.screenState\n                sidebarPanel: sidebar",
            "                screenState: root.screenState\n                fullscreen: root.fullscreen\n                sidebarPanel: sidebar",
            "PanelsLeft's fullscreen")
        drawers = out["modules/drawers/Drawers.qml"]
        drawers = swap(drawers, "                borderThickness: right.borderThickness\n                popouts: leftPanels.popouts\n",
                       "                borderThickness: right.borderThickness\n                fullscreen: right.hasFullscreen\n                popouts: leftPanels.popouts\n",
                       "Drawers.qml's right fullscreen")
        for win in ("top", "bottom"):
            drawers = swap(drawers, f"                borderThickness: {win}.borderThickness\n                others: rightPanels\n",
                           f"                borderThickness: {win}.borderThickness\n                fullscreen: {win}.hasFullscreen\n                others: rightPanels\n",
                           f"Drawers.qml's {win} fullscreen")
        out["modules/drawers/Drawers.qml"] = drawers
    # 2.6.0's screen rounding (border.screenRounding: the screen's corners drawn black, round): in each window that
    # covers a corner, over the rest as in Caelestia's one window (each draws it where it draws the border there).
    # 2.7.0's InvertedCorners, the same drawing gathered into a component, is a Loader itself (active only at a radius)
    if os.path.exists(os.path.join(src, "modules/drawers/ScreenCorners.qml")):
        out[part] = append_block(out[part], """
    // caelestia-overlay (split_windows): Caelestia's screen corners, in screen coordinates
    Loader {
        x: -root.area.x
        y: -root.area.y
        width: root.screen.width
        height: root.screen.height
        asynchronous: true
        active: root.contentItem.Config.border.screenRounding * root.roundingScale > 0

        sourceComponent: ScreenCorners {
            radius: root.contentItem.Config.border.screenRounding * root.roundingScale
        }
    }
}
""")
    elif os.path.exists(os.path.join(src, "components/effects/InvertedCorners.qml")):
        out[part] = swap(out[part], "import qs.components\n", "import qs.components\nimport qs.components.effects\n",
                         "the part window's effects import")
        out[part] = append_block(out[part], """
    // caelestia-overlay (split_windows): Caelestia's screen corners, in screen coordinates
    InvertedCorners {
        x: -root.area.x
        y: -root.area.y
        width: root.screen.width
        height: root.screen.height
        radius: root.contentItem.Config.border.screenRounding * root.roundingScale
    }
}
""")
    # The lock above every menu: as it locks, the Super and power menus close, and no screen's shell holds a focus grab
    # while it's locked (Drawers.qml's, by AgrosLock.locked). Choosing Sleep left the power menu open behind the lock,
    # its grab taken up again once the shell redrew after waking, and Hyprland gave the keyboard to nothing outside it:
    # typing on the lock screen went nowhere until a click
    # Menus (a dashboard card's disk menu, ...) inside the hover tracking, as Caelestia puts them in its one window's
    # interaction wrapper: on a part window's contentItem they were above it, and hovering one left the panel (a
    # dashboard opened by hovering closed)
    menu_rel = "components/controls/Menu.qml"
    out[menu_rel] = swap(read(menu_rel),
                         "        return contentWin ? contentWin.interactionWrapper : (win as QsWindow).contentItem;\n",
                         "        const partWin = win as PartWindow; // caelestia-overlay (split_windows): its hover tracking\n"
                         "        return contentWin ? contentWin.interactionWrapper : partWin ? partWin.interactions : (win as QsWindow).contentItem;\n",
                         "the menus' parent")
    out |= components("services/AgrosLock.qml")
    lock = read("modules/lock/Lock.qml")
    if "import qs.services\n" not in lock:
        lock = swap(lock, "import qs.components.misc\n", "import qs.components.misc\nimport qs.services\n", "the lock's imports")
    out["modules/lock/Lock.qml"] = swap(lock, """        id: lock

        signal unlock
""", """        id: lock

        signal unlock

        // caelestia-overlay (split_windows): said to the shell; the Super and power menus closed as it locks
        onLockedChanged: {
            AgrosLock.locked = locked;
            if (!locked)
                return;
            for (const s of Quickshell.screens) {
                const state = ShellState.forScreen(s);
                if (state) {
                    state.launcher = false;
                    state.session = false;
                }
            }
        }
""", "the lock's state")
    # The notification sidebar and the utilities panel where PanelsLeft.qml and a mirrored PanelsRight.qml put them:
    # each keeps the larger spacing on its inner sides and the smaller (the border makes up the rest) on the screen's
    # edges, wherever those are (Caelestia's margins are for the right edge, and the top or bottom one; mirroring moves
    # the panel, not its content's margins): on the left when mirrored, at the top for a utilities panel hanging from
    # it (fromTop), at the bottom for a sidebar rising from it (fromBottom; its card's square corners there too)
    sidebar = swap(read("modules/sidebar/Wrapper.qml"), """        anchors.leftMargin: Tokens.padding.large
        anchors.margins: CUtils.clamp(anchors.leftMargin - Config.border.thickness, 0, anchors.leftMargin)
        anchors.bottomMargin: anchors.leftMargin - 2
        anchors.topMargin: 0
""", """        // caelestia-overlay (split_windows): the smaller spacing on the screen's edges, wherever they are
        anchors.leftMargin: root.LayoutMirroring.enabled ? root.edgePadding : Tokens.padding.large
        anchors.margins: root.edgePadding
        anchors.bottomMargin: root.fromBottom ? 0 : Tokens.padding.large - 2
        anchors.topMargin: root.fromBottom ? Tokens.padding.large - 2 : 0
""", "sidebar content margins")
    sidebar = swap(sidebar, "            implicitWidth: Tokens.sizes.sidebar.width - content.anchors.leftMargin - content.anchors.margins\n",
                   "            implicitWidth: Tokens.sizes.sidebar.width - Tokens.padding.large - root.edgePadding\n"
                   "            fromBottom: root.fromBottom\n", "sidebar content width")
    sidebar = insert(sidebar, "    readonly property Props props: Props {}\n", """    // caelestia-overlay (split_windows): rising from the bottom (PanelsLeft.qml); its spacing on the screen's edges
    property bool fromBottom
    readonly property real edgePadding: CUtils.clamp(Tokens.padding.large - Config.border.thickness, 0, Tokens.padding.large)
""", before=False)
    content = swap(read("modules/sidebar/Content.qml"), """            topLeftRadius: 0
            topRightRadius: 0
""", """            topLeftRadius: root.fromBottom ? radius : 0
            topRightRadius: root.fromBottom ? radius : 0
            bottomLeftRadius: root.fromBottom ? 0 : radius
            bottomRightRadius: root.fromBottom ? 0 : radius
""", "sidebar card corners")
    content = insert(content, "    required property ScreenState screenState\n",
                     "    // caelestia-overlay (split_windows): rising from the bottom, its square corners there\n"
                     "    property bool fromBottom\n", before=False)
    utilities = swap(read("modules/utilities/Wrapper.qml"), """        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: Tokens.padding.large
""", """        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: Tokens.padding.large
        // caelestia-overlay (split_windows): the smaller spacing on the screen's edges, wherever they are
        anchors.leftMargin: root.LayoutMirroring.enabled ? root.totalPadding - anchors.margins : anchors.margins
        anchors.topMargin: root.fromTop ? root.totalPadding - anchors.margins : anchors.margins
""", "utilities content margins")
    utilities = insert(utilities, "    property real horizontalStretch\n",
                       "    // caelestia-overlay (split_windows): hanging from the top (PanelsLeft.qml)\n    property bool fromTop\n",
                       before=False)
    return out | {"modules/sidebar/Wrapper.qml": sidebar, "modules/sidebar/Content.qml": content,
                  "modules/utilities/Wrapper.qml": utilities}


def bar_side():
    # The bar on another edge, when the Settings app says so (bar.side). The split windows' layout does most of it
    # (drawers/: barEdge, set here). On the right: the shell as with it on the left, mirrored; Caelestia's own files that
    # place things by the bar's side: the bar's content against its window's inner edge (it slides in from the screen's
    # edge), the popouts beside it (and sliding out of it), the border's exclusive zones (the bar's on the right, a
    # border's on the left), the wallpaper's frame (wallpaper_in_borders: its margins, and its growth as the bar comes
    # in), the music visualiser's and the desktop clock's margin. The panels on the right edge move to the left one
    # (drawers/PanelsRight.qml). Along the top or bottom: bar_across. Left (Caelestia's own; AgrOS's default is the
    # bottom), nothing changes
    side = setting_values().get("bar.side")
    if side not in ("right", "top", "bottom"):
        return {}
    out = {}
    d = "modules/drawers/Drawers.qml"
    out[d] = swap(read(d), '        readonly property string barEdge: "left" // bar_side\n',
                  f'        readonly property string barEdge: "{side}" // bar_side\n', "the drawers' bar edge")
    if side != "right":
        return {**out, **bar_across(side)}
    ex = "modules/drawers/Exclusions.qml"
    t = swap(read(ex), """    ExclusionZone {
        anchors.left: true
        exclusiveZone: root.bar.exclusiveZone""", """    ExclusionZone {
        anchors.right: true // caelestia-overlay: the bar on the right (bar_side)
        exclusiveZone: root.bar.exclusiveZone""", "the bar's exclusive zone")
    out[ex] = swap(t, """    ExclusionZone {
        anchors.right: true
    }""", """    ExclusionZone {
        anchors.left: true // caelestia-overlay: the border's, on the left (bar_side)
    }""", "the border's exclusive zone")
    bw = "modules/bar/BarWrapper.qml"
    out[bw] = swap(read(bw), """        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right

        active: root.shouldBeVisible""", """        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left // caelestia-overlay: the bar on the right, sliding in from that edge (bar_side)

        active: root.shouldBeVisible""", "the bar's content")
    cw = "modules/bar/popouts/ClipWrapper.qml"
    t = swap(read(cw), "    property real offsetScale: x > 0 || content.hasCurrent ? 0 : 1\n",
             "    property real offsetScale: content.isDetached || content.hasCurrent ? 0 : 1 // caelestia-overlay: bar_side\n",
             "the popouts' open")
    t = swap(t, "    x: content.isDetached ? (parent.width - content.nonAnimWidth) / 2 : 0\n",
             "    x: content.isDetached ? (parent.width - content.nonAnimWidth) / 2 : parent.width - width // caelestia-overlay: beside the bar on the right (bar_side)\n",
             "the popouts' place")
    # (its x eased only to and from the middle, detached: against the bar it follows the popout's width as it changes,
    # else, a step behind it, each popout first stretched right, into the bar, then slid left)
    t = swap(t, """    Behavior on x {
        Anim {""", """    Behavior on x {
        enabled: content.isDetached // caelestia-overlay: bar_side

        Anim {""", "the popouts' easing")
    out[cw] = swap(t, """        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: (-implicitWidth - 5) * root.offsetScale""", """        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right // caelestia-overlay: out of the bar on the right (bar_side)
        anchors.rightMargin: (-implicitWidth - 5) * root.offsetScale""", "the popouts' slide")
    bg = "modules/background/Background.qml"
    t = read(bg)
    # (the wallpaper in the frame: wallpaper_in_borders's, when it's on)
    if "anchors.leftMargin: bar?.exclusiveZone ?? 0\n" in t:
        t = swap(t, """                anchors.leftMargin: bar?.exclusiveZone ?? 0
                anchors.topMargin: frame
                anchors.rightMargin: frame""", """                anchors.leftMargin: frame
                anchors.topMargin: frame
                anchors.rightMargin: bar?.exclusiveZone ?? 0 // caelestia-overlay: the bar on the right (bar_side)""",
                 "the wallpaper's frame")
        t = swap(t, "                        x: wallpaper.edge - wallpaper.anchors.leftMargin\n",
                 "                        x: 0 // (the bar on the right: grown from its left edge, bar_side)\n", "the wallpaper's growth")
    t = swap(t, "            anchors.leftMargin: Tokens.padding.extraLargeIncreased + Tokens.sizes.bar.innerWidth + Math.max(Tokens.padding.small, Config.border.thickness)\n",
             "            anchors.rightMargin: Tokens.padding.extraLargeIncreased + Tokens.sizes.bar.innerWidth + Math.max(Tokens.padding.small, Config.border.thickness) // caelestia-overlay: bar_side\n",
             "the desktop clock's margin")
    out[bg] = t
    vi = "modules/background/Visualiser.qml"
    t = swap(read(vi), "                    anchors.leftMargin: (ShellState.componentsFor(root.screen)?.bar?.exclusiveZone ?? 0) + Tokens.spacing.small * Config.background.visualiser.spacing\n",
             "                    anchors.rightMargin: (ShellState.componentsFor(root.screen)?.bar?.exclusiveZone ?? 0) + Tokens.spacing.small * Config.background.visualiser.spacing // caelestia-overlay: bar_side\n",
             "the visualiser's margin")
    out[vi] = swap(t, "                    Behavior on anchors.leftMargin {\n", "                    Behavior on anchors.rightMargin {\n", "the visualiser's margin's animation")
    return out


# (bar_across: an icon or text of the bar's, upright in it turned)
UPRIGHT = "rotation: 90 // caelestia-overlay: upright, the bar turned a quarter (bar_side)"


def upright(text, opening, what):
    """text with the item whose opening lines are opening (unique) turned upright (UPRIGHT after its first line)"""
    if text.count(opening) != 1:
        raise LookupError(what)
    first = opening.split("\n")[0]
    indent = len(first) - len(first.lstrip()) + 4
    return text.replace(opening, f"{first}\n{' ' * indent}{UPRIGHT}\n" + opening[len(first) + 1:])


def bar_across(side):
    # bar_side's along the top or bottom (side): the same bar turned a quarter, its top at the left (everything in it,
    # its popouts' places, the pointer's tests and its own: as it is, its y the screen's x), as long as the screen is
    # wide; its icons and texts turned back upright (a few words, as one: the clock's date). Its popouts under or over
    # it, along it under the entry; the zones, the wallpaper's frame, the visualiser's and the desktop clock's margin on
    # its edge. A top bar's clock opens the dashboard (drawers/: in the bar's window, dropping down under the clock)
    # instead of its calendar; the bar's other entries close it
    top = side == "top"
    out = {}
    ex = "modules/drawers/Exclusions.qml"
    t = swap(read(ex), """    ExclusionZone {
        anchors.left: true
        exclusiveZone: root.bar.exclusiveZone""", f"""    ExclusionZone {{
        anchors.{side}: true // caelestia-overlay: the bar along the {side} (bar_side)
        exclusiveZone: root.bar.exclusiveZone""", "the bar's exclusive zone")
    out[ex] = swap(t, f"""    ExclusionZone {{
        anchors.{side}: true
    }}""", f"""    ExclusionZone {{
        anchors.left: true // caelestia-overlay: the border's, on the left (bar_side)
    }}""", "the border's exclusive zone")

    bw = "modules/bar/BarWrapper.qml"
    t = swap(read(bw), "    visible: width > Config.border.thickness\n",
             "    visible: implicitWidth > Config.border.thickness // caelestia-overlay: its thickness, whichever its edge (bar_side)\n",
             "the bar's shown")
    out[bw] = swap(t, """        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right

        active: root.shouldBeVisible""", f"""        // caelestia-overlay: the bar along the {side}: the same bar turned a quarter (its top at the left), as long as
        // the screen is wide, against its window's inner edge as it slides in (bar_side)
        x: (root.width - width) / 2
        y: {"root.height - root.contentWidth / 2" if top else "root.contentWidth / 2"} - height / 2
        height: root.width
        rotation: -90

        active: root.shouldBeVisible""", "the bar's content")

    bar = "modules/bar/Bar.qml"
    t = read(bar)
    for entry in ("OsIcon {\n                        objectName: \"taskbarLogo\"\n",
                  "Power {\n                        objectName: \"taskbarPowerButton\"\n"):
        t = upright(t, "                    " + entry, "the bar's " + entry.split()[0])
    if top:
        t = insert(t, "\n    function closeTray(): void {\n", """
    // caelestia-overlay: the dashboard the clock opened (the bar on top: bar_side)
    property bool clockDashboard

    Connections {
        function onDashboardChanged(): void {
            if (!root.screenState.dashboard)
                root.clockDashboard = false;
        }

        target: root.screenState
    }
""")
        t = swap(t, """        const id = ch.entryId;
        const top = ch.y;
""", """        const id = ch.entryId;
        const top = ch.y;

        // caelestia-overlay: the bar on top: its clock opens the dashboard, dropping down under it (in its calendar's
        // place); the bar's other entries close the one it opened (bar_side)
        if (id === "clock" && Config.dashboard.showOnHover) {
            popouts.currentCenter = (ch.item as Item).mapToItem(root, 0, (ch.item as Item).implicitHeight / 2).y ?? 0;
            popouts.hasCurrent = false;
            clockDashboard = true;
            screenState.dashboard = true;
            return;
        }
        if (clockDashboard) {
            clockDashboard = false;
            screenState.dashboard = false;
        }
""", "the clock's dashboard")
    out[bar] = t

    # The icons and texts. Those of a feature turned off in Settings (or skipped) as Caelestia has them: the bar on its
    # edge all the same, not back on the left (clock_digits' Digits, scroll_lock's LockStatus.qml, the dock)
    comps = "modules/bar/components/"
    digits = "    component Digits: Row {\n" in read(comps + "Clock.qml")
    clock = ("    component Digits: Row {\n        id: digits\n",) if digits else (
        "        StyledText {\n            Layout.alignment: Qt.AlignHCenter\n            text: Time.hourStr\n",
        "        StyledText {\n            Layout.topMargin: -parent.spacing - 4\n            Layout.alignment: Qt.AlignHCenter\n"
        "            text: Time.minuteStr\n",
        "            sourceComponent: StyledText {\n                text: Time.format(\"ss\")\n")
    locks = ("        MaterialIcon {\n            id: lockIcon\n",)
    if "            id: lockIcon\n" not in read(comps + "status/LockStatus.qml"):
        locks = ("        MaterialIcon {\n            id: capslockIcon\n", "        MaterialIcon {\n            id: numlockIcon\n")
    dock = os.path.lexists(os.path.join(dst, comps + "Dock.qml"))
    for rel, openings in (
        ("workspaces/Workspace.qml", ("        StyledText {\n            animate: true\n",
                                      "        MaterialIcon {\n            fill: 1\n            grade: 25\n",
                                      "                delegate: MaterialIcon {\n                    id: win\n",
                                      # (the focused workspace's random shape: an oval lay on its side)
                                      "        MaterialShape {\n            implicitSize: Tokens.sizes.bar.innerWidth - Tokens.padding.small\n")),
        ("TrayItem.qml", ("    ColouredIcon {\n        id: icon\n",)),
        ("Clock.qml", clock + ("            sourceComponent: MaterialIcon {\n                text: \"calendar_month\"\n",
                               "            sourceComponent: ColumnLayout {\n                spacing: layout.spacing - 4\n",
                               "            sourceComponent: StyledText {\n                text: Time.amPmStr.toLowerCase()\n")),
        ("StatusIcons.qml", tuple(f"""                        {kind} {{
                            animate: true
                            text: {what}""" for kind, what in (("MaterialIcon", "Icons.getVolumeIcon"),
                                                                ("MaterialIcon", "Icons.getMicVolumeIcon"),
                                                                ("StyledText", "Hypr.kbLayout"),
                                                                ("MaterialIcon", "Nmcli.activeEthernet")))),
        ("status/BatteryStatus.qml", ("MaterialIcon {\n    required property color colour\n",)),
        ("status/BluetoothStatus.qml", ("        MaterialIcon {\n            animate: true\n            text: {\n",
                                        "            MaterialIcon {\n                id: device\n")),
        ("status/LockStatus.qml", locks),
        ("ActiveWindow.qml", ("    MaterialIcon {\n        id: icon\n",)),
    ) + ((("Dock.qml", ("                    IconImage {\n                        // Visual size every icon is scaled to",)),)
         if dock else ()):
        t = read(comps + rel)
        for o in openings:
            t = upright(t, o, f"{rel}'s {o.split()[0].removeprefix('delegate:')}")
        out[comps + rel] = t
    # The dock's open apps on the right of its pinned ones, where a turned column would put them on the left
    if dock:
        out[comps + "Dock.qml"] = swap(out[comps + "Dock.qml"], "    readonly property bool pinsFirst: false\n",
                                       "    readonly property bool pinsFirst: true\n", "the dock's order")
    # (the clock's hours and minutes side by side now: a colon between them, before the minutes)
    minutes = ("        Digits {\n" if digits else f"        StyledText {{\n            {UPRIGHT}\n") + \
        "            Layout.topMargin: -parent.spacing - 4\n            Layout.alignment: Qt.AlignHCenter\n            text: Time.minuteStr\n"
    out[comps + "Clock.qml"] = insert(out[comps + "Clock.qml"], minutes, f"""        // caelestia-overlay: the hours and minutes side by side, the bar along an edge: a colon between (bar_side)
        StyledText {{
            {UPRIGHT}
            Layout.topMargin: -parent.spacing - 4
            Layout.alignment: Qt.AlignHCenter
            text: ":"
            font: root.font.build()
            color: root.colour
        }}

""")

    cw = "modules/bar/popouts/ClipWrapper.qml"
    t = swap(read(cw), "    property real offsetScale: x > 0 || content.hasCurrent ? 0 : 1\n",
             "    property real offsetScale: content.isDetached || content.hasCurrent ? 0 : 1 // caelestia-overlay: bar_side\n",
             "the popouts' open")
    t = swap(t, """    implicitWidth: content.implicitWidth * (1 - offsetScale)
    implicitHeight: content.implicitHeight
""", f"""    // caelestia-overlay: the bar along the {side}: the popouts {"under" if top else "over"} it, along it at their entry, sliding
    // out of it (bar_side)
    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight * (1 - offsetScale)
""", "the popouts' size")
    t = swap(t, """    y: {
        if (content.isDetached)
            return (parent.height - content.nonAnimHeight) / 2;

        const off = content.currentCenter - borderThickness - content.nonAnimHeight / 2;
        const diff = parent.height - Math.floor(off + content.nonAnimHeight);
        if (diff < 0)
            return off + diff;
        return Math.max(off, 0);
    }
""", f"    y: content.isDetached ? (parent.height - content.nonAnimHeight) / 2 : {'0' if top else 'parent.height - height'}\n",
             "the popouts' place across")
    t = swap(t, "    x: content.isDetached ? (parent.width - content.nonAnimWidth) / 2 : 0\n", """    x: {
        if (content.isDetached)
            return (parent.width - content.nonAnimWidth) / 2;

        const off = content.currentCenter - borderThickness - content.nonAnimWidth / 2;
        const diff = parent.width - Math.floor(off + content.nonAnimWidth);
        if (diff < 0)
            return off + diff;
        return Math.max(off, 0);
    }
""", "the popouts' place along")
    t = swap(t, "    Behavior on x {\n        Anim {", """    Behavior on x {
        enabled: root.offsetScale < 1 // caelestia-overlay: from entry to entry along the bar (bar_side)

        Anim {""", "the popouts' easing along")
    t = swap(t, "    Behavior on y {\n        enabled: root.offsetScale < 1\n",
             "    Behavior on y {\n        enabled: content.isDetached // caelestia-overlay: bar_side\n", "the popouts' easing across")
    out[cw] = swap(t, """        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: (-implicitWidth - 5) * root.offsetScale""", f"""        anchors.horizontalCenter: parent.horizontalCenter
        anchors.{side}: parent.{side} // caelestia-overlay: out of the bar along the {side} (bar_side)
        anchors.{side}Margin: (-implicitHeight - 5) * root.offsetScale""", "the popouts' slide")
    wr = "modules/bar/popouts/Wrapper.qml"
    t = swap(read(wr), "    Behavior on implicitWidth {\n        Anim {", """    Behavior on implicitWidth {
        enabled: root.offsetScale < 1 // caelestia-overlay: the bar across: its width, not its height, set as it opens (bar_side)

        Anim {""", "the popouts' width easing")
    out[wr] = swap(t, "    Behavior on implicitHeight {\n        enabled: root.offsetScale < 1\n\n", "    Behavior on implicitHeight {\n",
                   "the popouts' height easing")

    bg = "modules/background/Background.qml"
    t = read(bg)
    # (the wallpaper in the frame: wallpaper_in_borders's, when it's on)
    if "anchors.leftMargin: bar?.exclusiveZone ?? 0\n" in t:
        t = swap(t, "                readonly property real edge: bar?.width ?? 0\n",
                 "                readonly property real edge: bar?.implicitWidth ?? 0 // caelestia-overlay: its thickness, whichever its edge (bar_side)\n",
                 "the wallpaper's edge")
        t = swap(t, """                anchors.leftMargin: bar?.exclusiveZone ?? 0
                anchors.topMargin: frame
                anchors.rightMargin: frame
                anchors.bottomMargin: frame""", f"""                anchors.leftMargin: frame
                anchors.topMargin: {"bar?.exclusiveZone ?? 0 // caelestia-overlay: the bar along the top (bar_side)" if top else "frame"}
                anchors.rightMargin: frame
                anchors.bottomMargin: {"frame" if top else "bar?.exclusiveZone ?? 0 // caelestia-overlay: the bar along the bottom (bar_side)"}""",
                 "the wallpaper's frame")
        t = swap(t, """                    Scale {
                        xScale: wallpaper.width > 0 ? (win.width - wallpaper.frame - wallpaper.edge) / wallpaper.width : 1
                    },
                    Translate {
                        x: wallpaper.edge - wallpaper.anchors.leftMargin
                    }""", f"""                    Scale {{
                        yScale: wallpaper.height > 0 ? (win.height - wallpaper.frame - wallpaper.edge) / wallpaper.height : 1
                    }},
                    Translate {{
                        y: {"wallpaper.edge - wallpaper.anchors.topMargin" if top else "0 // (grown from its top edge)"}
                    }}""", "the wallpaper's growth")
    out[bg] = swap(t, "            anchors.leftMargin: Tokens.padding.extraLargeIncreased + Tokens.sizes.bar.innerWidth + Math.max(Tokens.padding.small, Config.border.thickness)\n",
                   f"            anchors.{side}Margin: Tokens.padding.extraLargeIncreased + Tokens.sizes.bar.innerWidth + Math.max(Tokens.padding.small, Config.border.thickness) // caelestia-overlay: bar_side\n",
                   "the desktop clock's margin")
    vi = "modules/background/Visualiser.qml"
    t = swap(read(vi), "                    anchors.leftMargin: (ShellState.componentsFor(root.screen)?.bar?.exclusiveZone ?? 0) + Tokens.spacing.small * Config.background.visualiser.spacing\n",
             f"                    anchors.{side}Margin: (ShellState.componentsFor(root.screen)?.bar?.exclusiveZone ?? 0) + Tokens.spacing.small * Config.background.visualiser.spacing // caelestia-overlay: bar_side\n",
             "the visualiser's margin")
    out[vi] = swap(t, "                    Behavior on anchors.leftMargin {\n", f"                    Behavior on anchors.{side}Margin {{\n",
                   "the visualiser's margin's animation")
    return out


def lock_keys_once():
    # The Caps and Num Lock binds that re-read the lock badges (services/Hypr.qml's reloadDynamicConfs): made at every
    # shell start and never taken off, so each shell restart added another of each, all run on every press until the
    # next config reload. Each key's own taken off first, so there's one of each
    rel = "services/Hypr.qml"
    s = read(rel)
    # (after 2.6.0 one bind made for each key of a list: that one taken off first)
    each = "`eval hl.bind(${luaString(key)}, "
    if each in s:
        return {rel: swap(s, each, "`eval pcall(hl.unbind, ${luaString(key)}) hl.bind(${luaString(key)}, ", "the keys' bind")}
    # (each key it binds: Caps and Num Lock, and from 2.6.0 Caps Lock by its keycode too, code:66)
    keys = {"Caps_Lock", "Num_Lock"} | set(re.findall(r"'eval hl\.bind\(\"([^\"]+)\", ", s))
    for key in sorted(keys):
        s = swap(s, f"'eval hl.bind(\"{key}\", ", f"'eval pcall(hl.unbind, \"{key}\") hl.bind(\"{key}\", ", f"the {key} bind")
    return {rel: s}


def plain_terms():
    # Settings' words for the desktop's parts as the manual and the rest of AgrOS say them (a Windows user looks for the
    # app menu and quick settings, not a launcher and utilities): the Panels page's rows and its panels' titles, the
    # pages' descriptions, a few switches' words. Each in Caelestia's own words, swapped as they are
    out = {}
    for rel, pairs in (
        ("modules/nexus/pages/PanelsPage.qml", (('Tr.tr("Taskbar")', 'Tr.tr("Bar")'), ('Tr.tr("Launcher")', 'Tr.tr("App menu")'),
                                                ('Tr.tr("Utilities")', 'Tr.tr("Quick settings")'))),
        ("modules/nexus/pages/panels/TaskbarPanel.qml", (('title: Tr.tr("Taskbar")', 'title: Tr.tr("Bar")'),)),
        ("modules/nexus/pages/panels/LauncherPanel.qml", (('title: Tr.tr("Launcher")', 'title: Tr.tr("App menu")'),)),
        ("modules/nexus/pages/panels/UtilitiesPanel.qml", (('title: Tr.tr("Utilities")', 'title: Tr.tr("Quick settings")'),
                                                           ('Tr.tr("Show the idle inhibitor card")', 'Tr.tr("Show the Keep awake button")'))),
        ("modules/nexus/PageRegistry.qml", (('Tr.tr("Dashboard, taskbar, launcher, sidebar")',
                                             'Tr.tr("Bar, app menu, dashboard, quick settings, lock and sleep")'),
                                            ('Tr.tr("Poll intervals, lyrics backend")', 'Tr.tr("Notifications, media player, volume, battery")'))),
        ("modules/nexus/pages/apps/AppInfo.qml", (('text: Tr.tr("Launcher")', 'text: Tr.tr("App menu")'),
                                                  ('Tr.tr("Pin to the top of the launcher")', 'Tr.tr("Show first in the app menu")'),
                                                  ('Tr.tr("Hide from the launcher")', 'Tr.tr("Hide from the app menu")'))),
    ):
        text = read(rel)
        for old, new in pairs:
            text = swap(text, old, new, f"{rel}: {old}")
        out[rel] = text
    return out


def us_spelling():
    # Settings' own words in US English, as the rest of AgrOS (colors, favorites, behavior, visualizers): every
    # Tr.tr("...") text in its pages, word by word, wherever Caelestia has it (none left: nothing to do, not a skip)
    words = (("colour", "color"), ("Colour", "Color"), ("favourite", "favorite"), ("Favourite", "Favorite"),
             ("behaviour", "behavior"), ("Behaviour", "Behavior"), ("visualis", "visualiz"), ("centre", "center"),
             ("Centre", "Center"))
    def us(m):
        text = m.group(0)
        for old, new in words:
            text = text.replace(old, new)
        return text
    out = {}
    for dirpath, _, names in os.walk(os.path.join(src, "modules/nexus")):
        for name in sorted(names):
            if not name.endswith(".qml"):
                continue
            rel = os.path.relpath(os.path.join(dirpath, name), src)
            text = read(rel)
            new = re.sub(r'Tr\.tr(?:Ctx)?\("(?:[^"\\]|\\.)*"', us, text)
            if new != text:
                out[rel] = new
    return out


def nexus_title():
    # Nexus's window titled as the launcher and the manual call it, Settings, and while the search shows its results
    # (nexus_pages: in the page's place), "Search", not the page it was on before
    rel = "modules/nexus/WindowFactory.qml"
    page = "PageRegistry.pages[nexus.nState.currentPageIdx].label"
    searching = "property string searchText" in read("modules/nexus/NexusState.qml")
    shown = f'(nexus.nState.searchText.trim().length >= 2 ? Tr.tr("Search") : {page})' if searching else page
    s = swap(read(rel), f'            title: Tr.tr("Nexus — %1").arg({page})\n',
             f'            title: Tr.tr("Settings — %1").arg({shown}) // caelestia-overlay: nexus_title\n', "Nexus's title")
    return {rel: s}


def wallpaper_current():
    # Nexus's wallpapers: the one set marked (a ring in the scheme's primary colour, its name in it too), and the folder
    # holding it among the local ones; Caelestia marked none
    item = "modules/nexus/common/WallItem.qml"
    w = insert(read(item), "    property bool fillLabel: true\n", """    property bool current // caelestia-overlay: wallpaper_current (the wallpaper set)
""", before=False)
    # (over the picture's box, in the item, not in it: the picture's own part changes between Caelestia versions)
    w = insert(w, "    StateLayer {\n", """    // caelestia-overlay: wallpaper_current, a ring round the one set
    Rectangle {
        x: imgWrapper.x
        y: imgWrapper.y
        width: imgWrapper.width
        height: imgWrapper.height
        visible: root.current
        color: "transparent"
        radius: imgWrapper.radius
        border.width: Tokens.padding.small / 2
        border.color: Colours.palette.m3primary
    }

""")
    w = swap(w, "            color: Colours.palette.m3onSurfaceVariant\n",
             "            color: root.current ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant // caelestia-overlay: wallpaper_current\n",
             "wallpaper label colour")
    select = "modules/nexus/pages/wallandstyle/WallpaperSelect.qml"
    t = insert(read(select), '            text: Tr.tr("Featured wallpaper")\n',
               '            current: Wallpapers.actualCurrent === Quickshell.shellPath("assets/wallpaper.webp") // caelestia-overlay: wallpaper_current\n',
               before=False)
    t = insert(t, '                    source: String(modelData?.path ?? "")\n', """                    // caelestia-overlay: wallpaper_current, the one set, or the folder holding it
                    current: !!modelData && (modelData.parentDir === Paths.wallsdir ? Wallpapers.actualCurrent === modelData.path : Wallpapers.actualCurrent.startsWith(modelData.parentDir + "/"))
""", before=False)
    category = "modules/nexus/pages/wallandstyle/WallpaperCategory.qml"
    c = insert(read(category), '                source: String(modelData?.path ?? "")\n',
               '                current: !!modelData && Wallpapers.actualCurrent === modelData.path // caelestia-overlay: wallpaper_current\n',
               before=False)
    return {item: w, select: t, category: c}


def utilities_still():
    # A bottom bar's utilities panel, in the left border's column (split_windows' PanelsLeft.qml), shut: its width set
    # at once to where Caelestia's ends up, not following the notification sidebar's slide on the screen's other side
    # (Caelestia's width for it, beside the sidebar, follows the sidebar's). Its background's every step redrew that
    # whole column, 50 to 80 frames each time the sidebar opened or closed, for a shape above the screen: only its blob's
    # faint edge, along the screen's top, showed the slide. Settled, the same width as Caelestia's; open, Caelestia's
    rel = "modules/drawers/PanelsLeft.qml"
    wrapper = read("modules/utilities/Wrapper.qml")
    # (one line; Caelestia's main, as of 2026-11-29, a block that also eases it from its own width when it opens, the
    # same shut: made one line here)
    one = ("sidebar.width * (1 - sidebar.offsetScale) * horizontalStretch * sidebarLerp"
           " + Tokens.sizes.utilities.width * (1 - sidebarLerp)")
    block = """    implicitWidth: {
        const a = sidebar.width * (1 - sidebar.offsetScale) * horizontalStretch;
        const b = Tokens.sizes.utilities.width;
        const t = Math.min(sidebarLerp, Math.max(0, utilLerp));
        return a * t + b * (1 - t);
    }
"""
    if f"    implicitWidth: {one}\n" in wrapper:
        width = one
    elif block in wrapper and "    property real utilLerp: showUtils ? 0 : 1\n" in wrapper:
        width = "(() => { " + " ".join(line.strip() for line in block.splitlines()[1:-1]) + " })()"
    else:
        raise LookupError("the utilities panel's width")
    # (where it ends up: sidebarLerp 1 with the sidebar's state on (2.6.0: the sidebar active), 0 off; the sidebar's
    # offsetScale 0 when it's active)
    beside = next((c for c in ("screenState.sidebar", "sidebar.shouldBeActive") if f"        when: root.{c}\n" in wrapper), None)
    if not beside:
        raise LookupError("the panel's state beside the sidebar")
    if "            root.sidebarLerp: 1\n" not in wrapper:
        raise LookupError("the panel's lerp beside the sidebar")
    if "    property real offsetScale: shouldBeActive ? 0 : 1\n" not in read("modules/sidebar/Wrapper.qml"):
        raise LookupError("the sidebar's slide")
    s = swap(read(rel), "import Quickshell\n", "import Quickshell\nimport Caelestia.Config\n", "the column's imports")
    s = swap(s, """                horizontalStretch: 1
                fromTop: true
""", f"""                horizontalStretch: 1
                fromTop: true
                // caelestia-overlay (utilities_still): shut, where its width ends up, not the sidebar's slide on the other side
                implicitWidth: offsetScale < 1 ? {width} : {beside} ? (sidebar.shouldBeActive ? sidebar.width * horizontalStretch : 0) : Tokens.sizes.utilities.width
""", "the column's utilities panel")
    return {rel: s}
def panel_keys():
    # The keyboard to the panel that takes it, in the four windows: the power menu (Esc, the arrows, Enter), the Super
    # menu, and the notifications opened by their key (Super+N); Esc closes every panel open. Hyprland's focus grab gave
    # the keyboard to whichever of the screen's four windows was under the pointer, else any of them (its surfaces in a
    # hash map), and the pointer crossing another window that took the keyboard on demand gave it that one: the power
    # menu opened from the bar's button had the bar's window take it (Esc did nothing), and Super+K then a click on a
    # dashboard tab left Esc and typing going to the notifications' window, three panels open until a click outside. Now
    # only the window holding the panel takes the keyboard on demand, and the grab starts (or narrows) on that window
    # alone, the others added once Hyprland has given it the keyboard (a grab's window that has it keeps it). Super+N's
    # notifications hold the grab too while opened by their key (hovered, they're the pointer's again). Needs the four
    # windows (split_windows)
    d = "modules/drawers/Drawers.qml"
    t = read(d)
    for old, win in (("scope.barBottom && (scope.screenState.launcher || scope.screenState.session)", "left"),
                     ("scope.screenState.launcher || scope.screenState.session", "right"),
                     ("!scope.barBottom && (scope.screenState.launcher || scope.screenState.session)", "bottom")):
        t = swap(t, f"            wantsKeyboard: {old}\n", f"            wantsKeyboard: scope.keyboardWin === {win} // caelestia-overlay: panel_keys\n",
                 f"the {win} window's keyboard")
    t = swap(t, '            part: "top"\n', '            part: "top"\n            wantsKeyboard: scope.keyboardWin === top // caelestia-overlay: panel_keys\n',
             "the top window's keyboard")
    t = swap(t, "                if ((s.launcher && conf.launcher.enabled) || (s.session && conf.session.enabled))\n                    return true;\n",
             "                if ((s.launcher && conf.launcher.enabled) || (s.session && conf.session.enabled))\n                    return true;\n"
             "                if (scope.sidebarByKey)\n                    return true; // caelestia-overlay (panel_keys): Super+N's, for Esc\n",
             "the focus grab's panels")
    t = swap(t, "            windows: [left, right, top, bottom]\n",
             "            // caelestia-overlay (panel_keys): the keyboard's window alone at first, Hyprland giving it the keyboard\n"
             "            windows: scope.keyboardOnly && scope.keyboardWin ? [scope.keyboardWin] : [left, right, top, bottom]\n",
             "the focus grab's windows")
    t = swap(t, "        readonly property bool takesKeyboard: screenState.launcher || screenState.session\n", """\
        // caelestia-overlay (panel_keys): the window whose panel takes the keyboard: the power menu's, the Super menu's,
        // the notifications' opened by their key (Super+N; hovered, they're the pointer's again)
        readonly property bool sidebarByKey: screenState.sidebar && ctl.sidebarShortcutActive && (config?.sidebar.enabled ?? false)
        readonly property PartWindow keyboardWin: screenState.session ? right : screenState.launcher ? (barBottom ? left : bottom) : sidebarByKey ? (barTop ? top : right) : null
        // (the focus grab on that window alone for a moment as it changes: Hyprland gives the keyboard to the grab's
        // window under the pointer, else any)
        property bool keyboardOnly
        onKeyboardWinChanged: if (keyboardWin) {
            keyboardOnly = true;
            keyboardSettle.restart();
        }

        Timer {
            id: keyboardSettle

            interval: 150
            onTriggered: scope.keyboardOnly = false
        }

        readonly property bool takesKeyboard: keyboardWin !== null
""", "the keyboard's window")
    p = "modules/drawers/PartWindow.qml"
    w = swap(read(p), "        controller: root.controller\n", """\
        controller: root.controller

        // caelestia-overlay (panel_keys): Esc, in the window holding the keyboard, closes every panel open (Super+K's
        // four too, hovered or not: the Super menu's own Esc left the hovered ones open)
        Shortcut {
            sequence: "Escape"
            enabled: root.wantsKeyboard
            onActivated: {
                const s = root.screenState;
                s.session = false;
                s.sidebar = false;
                s.dashboard = false;
                s.utilities = false;
                s.osd = false;
                s.launcher = false; // (last: the keyboard not handed to the others on the way)
            }
        }
""", "the windows' Esc")
    return {d: t, p: w}


def no_sensor_temp():
    # A CPU or GPU temperature with no sensor to read it from (a VM): "—", not 0°C (Caelestia's services give 0 then), in
    # the dashboard's Performance tab and on the lock screen
    out = {}
    for rel, value, pad in (("modules/dashboard/performance/HeroCard.qml", "root.temperature", 16),
                            ("modules/lock/Resources.qml", "Cpu.temperature", 20)):
        out[rel] = swap(read(rel), f"{' ' * pad}text: Units.formatSensorTemp({value})\n",
                        f"{' ' * pad}text: {value} > 0 ? Units.formatSensorTemp({value}) : \"—\" // caelestia-overlay: no sensor, not 0°C\n",
                        f"{rel}'s temperature")
    return out


def network_settings():
    # The network popout's "Open settings" (Wi-Fi's and Ethernet's), as the sound and Bluetooth ones have: Settings'
    # Network page (the network popout's detached mode, Nexus at that page)
    rel = "modules/bar/popouts/Network.qml"
    return {rel: insert(read(rel), "    Connections {\n        function onActiveChanged(): void {\n", """\
    // caelestia-overlay (network_settings): Open settings, as the sound and Bluetooth popouts have
    IconTextButton {
        Layout.fillWidth: true
        Layout.topMargin: Tokens.spacing.medium
        inactiveColour: Colours.palette.m3primaryContainer
        inactiveOnColour: Colours.palette.m3onPrimaryContainer
        verticalPadding: Tokens.padding.extraSmall
        text: Tr.tr("Open settings")
        icon: "settings"

        onClicked: root.popouts.detachRequested("network")
    }

""")}


def weather_shared():
    # One forecast for the dashboard (and lock screen) and the desktop weather widget (widgets/shell.qml): each fetched
    # its own, Caelestia's hourly and the widget's half-hourly, so side by side they disagreed ("14° Partly cloudy" on the
    # desktop, "13°C Overcast" on the dashboard). Caelestia's weather service now fetches every half hour (again each
    # minute while it has none: a login before the network was up left it empty for an hour) and writes what it got to
    # ~/.cache/caelestia/agros-weather.json, which the widget shows (its own fetch only with no such file, fresh and for
    # the same setting)
    rel = "services/Weather.qml"
    t = swap(read(rel), "            hourlyForecast = hourlyList;\n", """\
            hourlyForecast = hourlyList;
            // caelestia-overlay (weather_shared): the desktop widget shows the same
            sharedFile.setText(JSON.stringify({ setting: GlobalConfig.services.weatherLocation, city: root.city, fetched: Date.now(), data: json }));
""", "the forecast's arrival")
    t = swap(t, "        interval: 3600000 // 1 hour\n", "        interval: 1800000 // caelestia-overlay (weather_shared): half an hour, as the desktop widget's was\n",
             "the forecast's refresh")
    return {rel: append_block(t, """
    // caelestia-overlay (weather_shared): no forecast yet (the network not up at login, a server that didn't answer):
    // tried again every minute, not left empty for an hour
    Timer {
        interval: 60000
        running: !root.cc
        repeat: true
        onTriggered: root.loc ? root.fetchWeatherData() : root.reload()
    }

    // caelestia-overlay (weather_shared): what was fetched, for the desktop weather widget
    FileView {
        id: sharedFile

        path: `${Paths.cache}/agros-weather.json`
        printErrors: false
    }
}
""")}


def weather_geocode_retry():
    # A weather place typed that Open-Meteo can't find (misspelt): asked again each minute (weather_shared's retry), not
    # at once in a loop. Caelestia's reload() after no results asked for the same name again straight away, one request
    # after another for as long as the shell ran. Its forecast emptied too ("No weather"), not the last place's left showing
    rel = "services/Weather.qml"
    return {rel: swap(read(rel), """            } else {
                loc = "";
                reload();
            }
""", """            } else {
                // caelestia-overlay (weather_geocode_retry): not found; asked again in a minute (reload() asked at once,
                // in a loop), the last place's forecast not left showing
                loc = "";
                cc = null;
                forecast = [];
                hourlyForecast = [];
            }
""", "a place not found")}


# What split_windows is made from: the features that change the drawers files, and those files' fingerprint after them
SPLIT_NEEDS = (bar_menu, bar_space_refit, edge_triggers, launcher_fullscreen, sidebar_alone, sidebar_fit,
               sidebar_from_top, sidebar_shape, sidebar_with_utilities, snap_preview, tray_click, window_peek)
# The four windows and the changes their panels' behaviours need, as one: no switch of their own (the four windows' is
# theirs), all or none applied (a trial run first: no copy of those behaviours for one window to fall back on)
SPLIT = {f.__name__ for f in SPLIT_NEEDS} | {"split_windows"}
SPLIT_READS = ("ContentWindow.qml", "Drawers.qml", "Exclusions.qml", "Interactions.qml", "Panels.qml", "Regions.qml")
# (each Caelestia drawers/ was checked against: 2.5.0's, and main's as of 2026-11-28, its sidebar shortcut mode drawers/
# has of its own, its sidebar switch, utilities hover and toplevels count ported, its game mode rounding added above;
# and main's as of 2026-12-04 (its Hyprland 0.57 update, #2260): ContentWindow finds the screen's special workspace by
# address, Hypr.specialWorkspaceFor, where PartWindow keeps finding it by name, which 0.57 still gives (the same one);
# and 2.6.0's (from main's of 12-04: its OSD and utilities showOnHover switches, Controller.qml's, bound above; its screen
# rounding added above; its fullscreen test moved into Hypr.hasFullscreenWindow, the same test PartWindow makes);
# and 2.7.0's (its blob backgrounds gathered into PanelBlobs.qml, the same BlobGroup and PanelBg as ContentWindow's were,
# PartWindow's PartBg as before; its screen corners into InvertedCorners, the same drawing as ScreenCorners, added above;
# its Panels' fullscreen, now required by Notifications.Wrapper, PanelsRight.qml and PanelsLeft.qml's, from the window's
# own hasFullscreen, as ContentWindow passes its own))
# Caelestia's LockStatus.qml the overlay's own was made from (2.5.0 and 2.6.0: the same file)
LOCKSTATUS_FROM = ("d9b5b0af2957b0e7a78dad963d550bb7ab94b835a04eb5fdd42bbf9a39811342",)
SPLIT_INPUTS = ("6246bdc1dac3708ca4f4346af41774cda15ebaef589feae10da9a13d2b40fa6e",
                "2cf64777d852c57f27f2cbe1382046bd4f250669e66aa2438812d79b28c5245e",
                "86132d4a63077e8856c9dbe50deb9ad6cae9ed75f8f5aca656309df7a47c5a83",
                "3ec6e0222c081ac325aedab93c96b6c4ffbe69d727b1adbee085982110cfc2cd",
                "3fff3cb9d2311d32a053c808eabc5deca55f35e4041d99854c1ad14f4d7687df")


# The changes, in the order they're applied. Each can be turned off in the Settings app (Features page), which lists
# them by this name (patch.py --list), but Settings' own (ALWAYS) and the shell in four windows' (SPLIT): its panel behaviours are one with it, one
# switch. A change that builds on another's version of a file still fits without it, or is in NEEDS
# (tests/caelestia-overlay.sh turns each one off alone)
FEATURES = (
    ("app menu pin buttons", launcher),
    ("bar dock", dock),
    ("app icons for windows whose class names no app", window_icons),
    ("settings: weather location picker and system clock", nexus_region),
    ("the dock's place kept when it's off", dock_space),
    ("bluetooth pairing", bluetooth),
    ("Spotify tray icon", spotify_tray),
    ("favorites first, all A-Z", favourites_az),
    ("app menu finds apps by what they are too: term, files...", launcher_by_kind),
    ("brightness on built-in screens only", internal_brightness),
    ("bar logo does nothing", logo_inert),
    ("Steam menu: installed games only", steam_installed_only),
    ("menus kept inside their window", menus_inside),
    ("tray menu: a click between items counts", tray_menu_gaps),
    ("lock screen dimmed like the login screen", lock_tint),
    ("lock screen text cursor", lock_cursor),
    ("critical battery hibernates, or suspends where it can't", battery_suspend),
    ("the power menu: log out, sleep, restart, shut down, Shut down in its color, an update's mark", power_menu),
    ("the power menu: Restart into Windows, where the boot menu has it", windows_restart),
    ("lock screen: a wrong password said at once", lock_instant_fail),
    ("Scroll Lock icon", scroll_lock),
    ("tray A-Z", tray_az),
    ("tray: right-click opens Wine apps' own menu", tray_menu_fallback),
    ("check for updates button", updates_button),
    ("settings button in the app menu", settings_button),
    ("AgrOS's settings in Caelestia's (Nexus)", nexus_pages),
    ("settings: quicker page changes, pages as wide as the window", nexus_snappy),
    ("settings: back and forward, no close button in its window", nexus_history),
    ("settings opened at a page (Updates from its notifications)", settings_open_at),
    ("tray opens on click", tray_click),
    ("lock badges re-read at login", lock_refresh),
    ("notification sidebar without quick settings", sidebar_notifs_only),
    ("notifications in neutral colors", notifs_neutral),
    ("AMOLED black: the shell's backgrounds pure black in dark mode, when Settings says so", amoled),
    ("clicking a notification runs its action and brings its app forward", notif_click),
    ("notification sidebar: no divider, ends above quick settings", sidebar_shape),
    ("notification sidebar: not with the power menu, closes the volume slider", sidebar_alone),
    ("notification sidebar slides down from the top", sidebar_from_top),
    ("notification sidebar closes without bouncing back", sidebar_close_settled),
    ("notification sidebar as tall as its notifications, at most half the screen, a shadow where it scrolls", sidebar_fit),
    ("app menu over fullscreen windows", launcher_fullscreen),
    ("workspaces highlighted on hover", workspace_hover),
    ("minimised windows in the bar's workspaces, dimmed", minimised_in_workspaces),
    ("notification sidebar with Super+K, merged with quick settings", sidebar_with_utilities),
    ("bar right-click menu: Task Manager, floating/tiling", bar_menu),
    ("dashboard calendar and weather in the system language", dashboard_language),
    ("dashboard gauges: small changes not animated (less GPU)", gauges_settle),
    ("text cursor stops blinking 10 s after typing (less GPU)", cursor_blink_rest),
    ("lock screen comes in like the login screen", lock_intro),
    ("lock screen: its corners nested evenly, the hourly forecast inside its box", lock_tidy),
    ("no volume popup at start or on a device change", osd_quiet_start),
    ("no warnings about a missing account picture", face_quiet),
    ("bar clock digits lined up", clock_digits),
    ("workspace previews on hover", workspace_preview),
    ("a calendar on hovering the bar's clock", clock_calendar),
    ("window peek: resting on a preview shows its windows alone", window_peek),
    ("lock screen sleep, restart and power off", lock_power),
    ("window snapping preview", snap_preview),
    ("panels open from the screen's very edge, not while dragging", edge_triggers),
    ("windows fitted again when the bar's space changes", bar_space_refit),
    ("a rotated or changed screen keeps its bar's workspaces", screens_followed),
    ("a wallpaper of its own for each screen", screen_wallpapers),
    ("the wallpaper inside the bar and border", wallpaper_in_borders),
    ("lock screen: each screen's own wallpaper", lock_main_screen),
    ("the bar's popout kept across the gaps between its entries", bar_gaps),
    ("the tray opens over the dock, nothing beside it squeezed", tray_over_dock),
    ("the shell in four windows, each redrawn on its own (less GPU), with its panels' behaviors", split_windows),
    ("the bar on the right, top or bottom, when Settings puts it there", bar_side),
    ("going to sleep: locked first, media paused, the screens black at once, typing on the lock after waking", lock_sleep),
    ("Caps and Num Lock badges' keys bound once, not again at each shell restart", lock_keys_once),
    ("settings: titled Settings, Search while searching", nexus_title),
    ("settings in AgrOS's words: bar, app menu, quick settings", plain_terms),
    ("settings in US English: colors, favorites, behavior", us_spelling),
    ("settings: the wallpaper set marked among the wallpapers", wallpaper_current),
    ("a bottom bar's quick settings, shut, still while the sidebar slides (less GPU)", utilities_still),
    ("Esc closes the open panels; the power menu and Super+N's notifications take the keyboard", panel_keys),
    ("no temperature sensor (a VM): a dash for the CPU's and GPU's, not 0 degrees", no_sensor_temp),
    ("the network popout's Open settings button (Wi-Fi and Ethernet)", network_settings),
    ("one forecast for the dashboard and the desktop weather widget, refreshed every half hour", weather_shared),
    ("a weather place that isn't found asked for again each minute, not in a loop", weather_geocode_retry),
)


_values = None


def setting_values():
    """The Settings app's values (dots-settings values), read once; none when it can't be read. By the account's home,
    not $HOME: run as you from root (sudo, su), it may be root's"""
    global _values
    if _values is None:
        # (DOTS_SETTINGS: another settings command, for tests/caelestia-overlay.sh)
        cli = os.environ.get("DOTS_SETTINGS") or f"{pwd.getpwuid(os.getuid()).pw_dir}/.local/bin/dots-settings"
        try:
            _values = json.loads(subprocess.run([cli, "values"], capture_output=True, text=True).stdout)
        except (OSError, ValueError):
            _values = {}
        if not isinstance(_values, dict):
            _values = {}
    return _values


# Settings' own working, always on, no switch (not in --list): its AgrOS pages (the Features page with these switches
# among them; off, nothing in Settings could turn it on again) and its opening at a page (update notifications' Updates)
ALWAYS = {"nexus_pages", "settings_open_at"}


def turned_off():
    """The features turned off in the Settings app (dots-settings, setting caelestia.<function name>); ALWAYS's never,
    whatever an older Settings saved"""
    out = {f.__name__ for _, f in FEATURES if f.__name__ not in SPLIT | ALWAYS and setting_values().get(f"caelestia.{f.__name__}") is False}
    return out | (SPLIT if setting_values().get("caelestia.split_windows") is False else set())


# Features that build on another's version of a file (or, the utilities sidebar, on its trigger's geometry; the sidebar's
# shape on the utilities panel's height, known while closed only with sidebar_notifs_only) and don't fit without it: off when that one is off or skipped. Several: it needs one of them (window peek: the dock's or the
# workspace preview's popout, the previews it works on), off when all are
NEEDS = {"bar_side": ("split_windows",), "utilities_still": ("split_windows",), "lock_tidy": ("lock_intro",), "nexus_snappy": ("nexus_pages",), "settings_open_at": ("nexus_pages",), "nexus_history": ("nexus_snappy",), "sidebar_shape": ("sidebar_notifs_only",), "settings_button": ("updates_button",), "sidebar_from_top": ("sidebar_shape",), "sidebar_fit": ("sidebar_from_top",),
         "sidebar_with_utilities": ("sidebar_from_top",),
         "window_peek": ("dock", "workspace_preview")}
# (changes built on one of mine: off with it; the four windows' files, the weather's minute retry)
NEEDS |= {"panel_keys": ("split_windows",), "weather_geocode_retry": ("weather_shared",)}
NEEDS |= {"windows_restart": ("power_menu",)}  # (its anchors are power_menu's order)
# ...and features that need every one of a list: off when any of them is off or skipped
NEEDS_ALL = {"split_windows": tuple(f.__name__ for f in SPLIT_NEEDS), "tray_over_dock": ("tray_click", "bar_menu")}

def off_with(fid):
    """What turning one off turns off too (those needing it, NEEDS_ALL's or NEEDS' alone, and so on): the Settings app
    says it on its switch (16 of them took the bar's place from the bottom back to the left, unsaid)"""
    found, todo = [], [fid]
    while todo:
        x = todo.pop(0)
        for y, ns in [*NEEDS_ALL.items(), *((k, v) for k, v in NEEDS.items() if len(v) == 1)]:
            if x in ns and y not in found:
                found.append(y)
                todo.append(y)
    return found


if sys.argv[1:] == ["--list"]:
    names = {f.__name__: name for name, f in FEATURES}
    def also(fid):
        """What turning it off turns off too, by their switches: the four windows' for any of theirs"""
        def said(ids):
            return [names[y] for y in ids if y not in SPLIT] + ([names["split_windows"]] if SPLIT & set(ids) else [])
        out = said([y for y in off_with(fid) if fid != "split_windows" or y not in SPLIT])
        # (one needing one of several, NEEDS': off with this one when the others are off too, said so. Both the dock's
        # and the workspace previews' off took window peek, the four windows and the bar's place with them, unsaid)
        for y, ns in NEEDS.items():
            if len(ns) > 1 and fid in ns:
                rest = " and ".join(names[n] for n in ns if n != fid)
                out += [f"{lab} (when {rest} is off too)" for lab in said([y, *off_with(y)]) if lab not in out]
        return out
    print(json.dumps([{"id": f.__name__, "label": name, **({"also_off": also(f.__name__)} if also(f.__name__) else {})}
                      for name, f in FEATURES if f.__name__ not in (SPLIT - {"split_windows"}) | ALWAYS]))
    sys.exit(0)
src, dst = sys.argv[1], sys.argv[2]
labels = {f.__name__: name for name, f in FEATURES}


def apply_all(off, say=print, unfit=()):
    """Every feature not in off, in order, into dst: (ok, the ones skipped, those of them that failed, those applied).
    unfit: those of off that didn't fit (what needs them said as skipped with them, not off)"""
    off = set(off)
    skipped = set(unfit)  # (what didn't fit: what needs it is skipped too, said as one, not "Off" as if turned off)
    failed = {}  # (of those, the ones whose patch failed, not didn't fit: their error)
    patched = set()
    ok = True
    # (amoled last: on Caelestia after 2.6.0 it changes the colours where every file uses them, the other features'
    # files too, and before them their anchors on those colours wouldn't match)
    for name, feature in sorted(FEATURES, key=lambda f: f[1] is amoled):
        if feature.__name__ in off:
            say(f"Off: {name}")
            continue
        needs = NEEDS.get(feature.__name__, ())
        if needs and all(n in off for n in needs):
            off.add(feature.__name__)
            if any(n in skipped for n in needs):
                skipped.add(feature.__name__)
                # (only the ones that didn't fit named so: another of them may be off by your choice)
                unfit = [labels[n] for n in needs if n in skipped and n not in failed]
                broke = [f"{labels[n]} failed ({failed[n]})" for n in needs if n in failed]
                chosen = [labels[n] for n in needs if n not in skipped]
                why = ([f"{' and '.join(unfit)} didn't fit"] if unfit else []) + broke + \
                    ([f"{' and '.join(chosen)} turned off"] if chosen else [])
                say(f"WARNING: {name} skipped, it needs {' or '.join(labels[n] for n in needs)}: {', '.join(why)}")
            else:
                say(f"Off: {name} (needs {' or '.join(labels[n] for n in needs)})")
            continue
        gone = [n for n in NEEDS_ALL.get(feature.__name__, ()) if n in off]
        if gone:
            off.add(feature.__name__)
            if any(n in skipped for n in gone):
                skipped.add(feature.__name__)
                say(f"WARNING: {name} skipped, it needs {' and '.join(labels[n] for n in gone)}, which didn't fit")
            else:
                say(f"Off: {name} (needs {' and '.join(labels[n] for n in gone)})")
            continue
        try:
            write(feature())
            say(f"Patched: {name}")
            patched.add(feature.__name__)
        except LookupError as e:
            ok = False
            off.add(feature.__name__)  # (and what builds on it: NEEDS)
            skipped.add(feature.__name__)
            say(f"WARNING: {name} skipped, this Caelestia version doesn't fit the patch ({e})")
        except Exception as e:  # any other failure skips this one, not the rest
            ok = False
            off.add(feature.__name__)
            skipped.add(feature.__name__)
            failed[feature.__name__] = f"{type(e).__name__}: {e}"
            say(f"WARNING: {name} skipped, it failed ({failed[feature.__name__]})")
    return ok, skipped, failed, patched


off = turned_off()
split_failed = False
# The four windows with their panels' behaviours (SPLIT): all of them, or none (Caelestia's own panels), tried first in a
# throwaway copy. One half applied had no one-window copy of those behaviours to fall back on
if "split_windows" not in off:
    real, trial = dst, tempfile.mkdtemp(prefix="caelestia-overlay-trial-")
    try:
        subprocess.run(["cp", "-as", os.path.join(os.path.realpath(src), "."), trial], check=True)
        dst = trial
        notes = []
        _, unfit, _, applied = apply_all(off, lambda line: notes.append(line))
    finally:
        dst = real
        shutil.rmtree(trial, ignore_errors=True)
    if SPLIT & unfit:
        # (each of theirs that didn't fit, by its name: theirs have no switch, so the four windows' says why)
        why = [f"{labels[f]}, {n.split(' skipped, ', 1)[1]}" for n in notes for f in sorted(SPLIT)
               if n.startswith(f"WARNING: {labels[f]} skipped, ")]
        print(f"WARNING: {labels['split_windows']} skipped, Caelestia's own panels instead: {'; '.join(why)}")
        off |= SPLIT
        split_failed = True
    elif not SPLIT <= applied:
        # (one of them needs a change you turned off: off with it, as by its own switch)
        chosen = sorted({labels[n] for f in SPLIT for n in (*NEEDS.get(f, ()), *NEEDS_ALL.get(f, ())) if n not in SPLIT and n in off})
        print(f"Off: {labels['split_windows']} (needs {' and '.join(chosen)})")
        off |= SPLIT
        split_failed = True
# (the group's members said nothing of: no switch of their own; the four windows' "Off" not after its warning)
quiet = SPLIT if split_failed else SPLIT - {"split_windows"}
ok, skipped, failed, _ = apply_all(off, lambda line: None if any(line.startswith(f"Off: {labels[f]}") for f in quiet) else print(line),
                                  SPLIT if split_failed and SPLIT & unfit else ())
ok = ok and not (split_failed and SPLIT & unfit)
# (3, not 1: Python's own exit on a crash, which caelestia-overlay must not take for a run that got to the end)
sys.exit(0 if ok else 3)
