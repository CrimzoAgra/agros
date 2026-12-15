// Super+Tab workspace switcher in Caelestia's style: a row of live previews of the workspaces that have windows, the
// current one first, then the last used first (as Alt+Tab orders windows). Tab cycles on from the current one.
//   Super+Tab / Super+Shift+Tab  open it on the next / previous one, or move along; releasing Super goes there
//   Escape cancels; clicking a preview goes there (the mouse over one only highlights it: Tab, the arrow keys or a
//   click pick)
// Alt+Tab opens the same panel for the windows of the current workspace instead (minimised ones too, which come
// back when picked), most recently used first, so a quick Alt+Tab goes to the previous window; releasing Alt picks.
// A × on the selected card and the one under the mouse closes that window (Alt+Tab), or moves that workspace's windows
// to the nearest one with windows (Super+Tab: dots.clean_workspace in user/workspaces.lua); the switcher stays open.
// Snap Assist, as on Windows: a window snapped into a half with the other half empty (user/windows.lua tells it:
// "agros_assist <screen> <half> <the window> x y w h"), the same window cards for the workspace's other windows, in
// that half; the one clicked (or Enter) fills it (dots.snap_to), Esc or a click elsewhere leaves it empty. Letting go
// of Super or Alt picks nothing there (a window dropped with Super held)
// The keys are bound in ~/.config/caelestia/user/keys.lua to these global shortcuts: Hyprland hands them over in the
// order they happen, so a quick Super+Tab (Super let go before this has even opened) still switches. Workspaces are
// columns as in the synced Super+N: workspace N is N on every screen, and switching goes through
// dots.goto_workspace(N) there. The previews show the screen the switcher opens on; the icons under them, the windows
// on every screen.
// Started at login (qs -c switcher -d, user/keys.lua) and kept running, so it opens at once. Separate from Caelestia,
// so Caelestia updates don't touch it.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets

ShellRoot {
    id: root

    readonly property string home: Quickshell.env("HOME")

    // The wallpaper Caelestia shows (the file it names in path.txt, followed as it changes: a URL of the fixed link to
    // it, "current", kept the old picture in the image cache after a change); a file URL, each part encoded ("#", "%")
    FileView {
        path: `${root.home}/.local/state/caelestia/wallpaper/path.txt`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.wallpaperFile = text().trim()
    }
    property string wallpaperFile
    // A screen's own wallpaper, set in Settings (screens.<its description>.wallpaper in settings.json, as Caelestia's
    // background reads it): the previewed screen's, else the one for every screen
    FileView {
        path: `${root.home}/.config/dots/settings.json`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const all = JSON.parse(text());
                root.settings = all && typeof all === "object" ? all : {};
            } catch (e) {
                root.settings = {};
            }
        }
        onLoadFailed: root.settings = {}
    }
    property var settings: ({})
    readonly property string screenWallpaper: {
        const own = settings[`screens.${monitor?.description ?? ""}.wallpaper`];
        return typeof own === "string" ? own : "";
    }
    readonly property string wallpaper: {
        const p = screenWallpaper || wallpaperFile || `${home}/.local/state/caelestia/wallpaper/current`;
        return `file://${p.split("/").map(encodeURIComponent).join("/")}`;
    }

    // Caelestia's colours: ../common/Scheme.qml (not an import: Quickshell blocks those from outside this folder)
    Loader {
        id: scheme
        source: `file://${Quickshell.shellPath("../common/Scheme.qml")}`
    }
    // Caelestia's fonts (../common/Scheme.qml too)
    readonly property string bodyFont: scheme.item?.body ?? "JetBrainsMono Nerd Font"
    readonly property string monoFont: scheme.item?.mono ?? "JetBrainsMono Nerd Font"
    function c(name: string): color {
        return scheme.item?.c(name) ?? "transparent";
    }

    property bool open: false
    // Super+click free for the previews while open (Caelestia's window drag otherwise takes it: keys.lua)
    onOpenChanged: {
        openedOn = open ? (mode === "assist" ? Hyprland.monitors.values.find(m => m.name === assistScreen) ?? Hyprland.focusedMonitor : Hyprland.focusedMonitor) : null;
        cleaning = [];
        Quickshell.execDetached(["hyprctl", "eval", `dots.switcher_open(${open})`]);
    }
    property string mode: "workspaces" // or "windows" (Alt+Tab), "assist" (Snap Assist)
    property var cards: [] // workspace columns (1-10), or windows, in the order shown
    property int selected: 0
    property var wasActive: null // Alt+Tab: the window active when it opened (its first card)
    // Snap Assist: the half to fill, its screen, and its box on that screen
    property string assistZone
    property string assistScreen
    property var assistArea: null

    // The screen it opened on, kept while it's open: the focused screen follows the pointer, and the switcher jumped to
    // the other screen (its previews that screen's) when the mouse crossed over. One unplugged meanwhile: the focused one
    property HyprlandMonitor openedOn: null
    readonly property HyprlandMonitor monitor: open && openedOn ? openedOn : Hyprland.focusedMonitor
    readonly property int current: column(activeId())

    // A window's workspace as Hyprland last reported it (the IPC data, refreshed before each use), Quickshell's object
    // only when that's missing: a window that opened on a workspace Quickshell wasn't tracking yet (this starts at
    // login, before workspace 1 exists) has none, and Alt+Tab then found no windows at all until the switcher was
    // restarted
    function wsOf(t: var): var {
        return t.lastIpcObject?.workspace ?? t.workspace ?? null;
    }
    // The live value (it follows Super+N; the IPC copy only updates when asked), that copy only when it's missing (at login)
    function activeId(): int {
        return monitor?.activeWorkspace?.id ?? monitor?.lastIpcObject?.activeWorkspace?.id ?? 1;
    }

    // Workspace id -> its column: 1-10 on the 1st screen, 11-20 on the 2nd... (0 for special workspaces). With one
    // screen nothing is folded: 11 and up are workspaces of their own there (dots.goto_workspace does the same)
    function column(id: int): int {
        return id > 0 ? (Hyprland.monitors.values.length >= 2 ? (id - 1) % 10 + 1 : id) : 0;
    }

    // A window's column, minimised ones included (they wait on special:minimised-N for workspace N: user/windows.lua)
    function columnOf(t: var): int {
        const min = wsOf(t)?.name?.match(/^special:minimised-(\d+)$/);
        return min ? column(parseInt(min[1])) : column(wsOf(t)?.id ?? 0);
    }

    // (not X11 apps' menus either, as workspaceWindows: an open one made a card, an icon and a × of its own)
    function windowsIn(col: int): var {
        return Hyprland.toplevels.values.filter(t => wsOf(t) && columnOf(t) === col && t.lastIpcObject?.mapped
            && !(t.lastIpcObject.tags ?? []).some(g => g.startsWith("xwl_popup")));
    }

    // Whether a workspace has windows the Super+Tab × moves or joins: not pinned ones, which show on every workspace
    // (dots.clean_workspace's place(), user/workspaces.lua)
    function movableIn(col: int): bool {
        return windowsIn(col).some(t => !t.lastIpcObject?.pinned);
    }

    // The current workspace's windows (and its minimised ones, on special:minimised-N: user/windows.lua), last used first.
    // Those you minimised come last, the latest minimised at the very end, as on Windows (tagged minimised_last by
    // dots.minimise_window; not a fullscreen window or a game left with Alt+Tab, which is next in line to go back to).
    // The fullscreen window or game the last switch left behind (tagged minimised_next there) is second, whatever
    // Hyprland's order says: moved away, it handed the focus to a third window for a moment, which Alt+Tab then went
    // to instead of back. Not X11 apps' menus (tagged xwl_popup in user/apps.lua)
    function workspaceWindows(): var {
        const ws = activeId();
        const tagged = (t, tag) => (wsOf(t)?.id ?? 0) < 1 && (t.lastIpcObject.tags ?? []).includes(tag) ? 1 : 0;
        const last = t => tagged(t, "minimised_last");
        const list = Hyprland.toplevels.values.filter(t => {
            const ipc = t.lastIpcObject;
            return ipc?.mapped && (wsOf(t)?.id === ws || wsOf(t)?.name === `special:minimised-${ws}`) && !(ipc.tags ?? []).some(g => g.startsWith("xwl_popup"));
        }).sort((a, b) => last(a) - last(b) || (last(a) ? -1 : 1) * (recency(a) - recency(b)));
        const next = list.findIndex(t => tagged(t, "minimised_next"));
        if (next > 1)
            list.splice(1, 0, list.splice(next, 1)[0]);
        return list;
    }

    // How recently a window was focused, 0 the latest. Never focused (Hyprland's -1: a store launcher minimised as it
    // opened, a window opened in the background) or unknown: last, not ahead of the active window (a quick Alt+Tab
    // then went to the window you were already on)
    function recency(t: var): int {
        const id = t.lastIpcObject?.focusHistoryID ?? -1;
        return id >= 0 ? id : 1e6;
    }

    function stepWindows(dir: int): void {
        if (open && mode !== "windows")
            return;
        if (!open) {
            Hyprland.refreshToplevels();
            Hyprland.refreshMonitors();
            const list = workspaceWindows();
            if (!list.length)
                return;
            cards = list;
            wasActive = list[0];
            selected = 0;
            mode = "windows";
            open = true;
        }
        selected = (selected + dir + cards.length) % cards.length;
    }

    // Snap Assist (f: the event's words): the current workspace's windows but the one just snapped, minimised ones too
    function assist(f: var): void {
        if (open || f.length !== 8)
            return;
        const list = workspaceWindows().filter(t => `0x${t.address}` !== f[3]);
        if (!list.length)
            return;
        assistScreen = f[1];
        assistZone = f[2];
        assistArea = Qt.rect(+f[4], +f[5], +f[6], +f[7]);
        cards = list;
        wasActive = null;
        selected = 0;
        mode = "assist";
        open = true;
    }

    function step(dir: int): void {
        if (open && mode !== "workspaces")
            return;
        if (!open) {
            mode = "workspaces";
            Hyprland.refreshToplevels();
            const used = new Set(Hyprland.toplevels.values.map(t => columnOf(t)).filter(c => c > 0));
            used.add(current);
            // As Alt+Tab: the current one first, then the last used first (by its most recently focused window), so a
            // quick Super+Tab goes back to the previous workspace; never-used ones last, in number order
            const last = col => Math.min(1e6, ...windowsIn(col).map(t => recency(t)));
            cards = [...used].sort((a, b) => (b === current) - (a === current) || last(a) - last(b) || a - b);
            selected = 0;
            open = true;
        }
        selected = (selected + dir + cards.length) % cards.length;
    }

    // Arrow keys: along the cards, in either mode
    function move(dir: int): void {
        if (open)
            selected = (selected + dir + cards.length) % cards.length;
    }

    // A window closing while the window cards are up: its card goes (it would freeze, and picking it do nothing)
    Connections {
        target: Hyprland.toplevels
        function onValuesChanged(): void {
            if (!root.open)
                return;
            // (Super+Tab: a workspace whose last window closed meanwhile, but the one you're on: releasing on it went to
            // an empty workspace)
            if (root.mode === "workspaces") {
                root.keepCards(root.cards.filter(c => c === root.current || Hyprland.toplevels.values.some(t => root.columnOf(t) === c)));
                return;
            }
            root.keepCards(root.cards.filter(c => Hyprland.toplevels.values.includes(c)));
            if (!root.cards.length)
                root.open = false;
        }
    }

    // Cards gone (a window closed, a workspace emptied by its ×): the selection stays on the card it was on (its index
    // moves when one before it goes), else goes to the one before it: not on to the next, which releasing would pick
    // though it was never chosen
    function keepCards(kept: var): void {
        const old = cards;
        let i = selected;
        while (i > 0 && !kept.includes(old[i]))
            i--;
        cards = kept;
        selected = Math.max(0, kept.indexOf(old[i]));
    }

    function commit(): void {
        if (!open)
            return;
        open = false;
        if (mode === "assist") {
            const w = cards[selected];
            if (w)
                Quickshell.execDetached(["hyprctl", "eval", `dots.snap_to("0x${w.address}", "${assistZone}", "${assistScreen}")`]);
            return;
        }
        if (mode === "windows") {
            const w = cards[selected];
            // dots.focus_window (user/windows.lua) also brings a floating window to the front and a minimised one back;
            // true: it's Alt+Tab, which minimises a fullscreen window left behind
            // (by the window, not card 0: the active one closing while Alt is held moves the picked one to card 0)
            if (w && (w !== wasActive || (wsOf(w)?.id ?? 0) < 1))
                Quickshell.execDetached(["hyprctl", "eval", `dots.focus_window("0x${w.address}", true)`]);
            return;
        }
        const col = cards[selected];
        if (col && col !== current)
            Quickshell.execDetached(["hyprctl", "eval", `dots.goto_workspace(${col})`]);
    }

    // A card's ×: on the selected card and the one under the mouse; clicking it only does this (not a pick). The title
    // bars' close button (user/titlebars.lua, the hyprbars patch): 40x32, no background, Material Symbols "close" at
    // 16 px in onSurface; under the mouse a 6 px-rounded pill 4 px in from its edges, in error with an onError icon. On a
    // frame narrower than three of it (a tall window's in Alt+Tab), all of it smaller in proportion
    component CloseButton: Item {
        id: cb

        property bool shown
        readonly property bool hovered: cbMouse.containsMouse
        signal clicked

        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 6
        implicitWidth: 40
        implicitHeight: 32
        scale: Math.min(1, (parent?.width ?? 120) / 120)
        transformOrigin: Item.TopRight
        visible: shown || hovered

        Rectangle {
            anchors.fill: parent
            anchors.margins: 4
            radius: 6
            color: root.c("error")
            visible: cb.hovered
        }

        Text {
            anchors.centerIn: parent
            text: "close"
            font.family: "Material Symbols Rounded"
            font.pixelSize: 16
            color: cb.hovered ? root.c("onError") : root.c("onSurface")
        }

        MouseArea {
            id: cbMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: cb.clicked()
        }
    }

    // Alt+Tab's ×: the window closes as with its close key (asked, not killed; its card goes when it has: the toplevels
    // Connections above)
    function closeWindow(w: var): void {
        Quickshell.execDetached(["hyprctl", "eval", `hl.dispatch(hl.dsp.window.close({ window = "address:0x${w.address}" }))`]);
    }

    // Super+Tab's ×: its windows go to the nearest workspace with windows (dots.clean_workspace, user/workspaces.lua);
    // its card goes too, unless it's the current one, once its windows have left (Hyprland's movewindow events refresh
    // the windows' data, the Connections below): with nowhere to go (merge_target found none) they stay, and so does it
    property var cleaning: []
    function cleanWorkspace(col: int): void {
        Quickshell.execDetached(["hyprctl", "eval", `dots.clean_workspace(${col})`]);
        if (col !== current && cards.includes(col))
            cleaning = [...cleaning, col];
    }
    readonly property var cleaned: open && mode === "workspaces" ? cleaning.filter(c => !movableIn(c)) : []
    onCleanedChanged: {
        if (!cleaned.length)
            return;
        keepCards(cards.filter(c => !cleaned.includes(c)));
        cleaning = cleaning.filter(c => !cleaned.includes(c));
    }

    // A window's icon: the dock's and bar's lookup, ../common/WindowApps.qml
    Loader {
        id: windowApps
        source: `file://${Quickshell.shellPath("../common/WindowApps.qml")}`
    }
    // (apps: the app list's length, passed only so a binding calling this is looked up again once that list has loaded)
    function iconFor(id: string, apps: int): string {
        return Quickshell.iconPath(windowApps.item?.iconName(id) ?? "", "application-x-executable");
    }
    // What a window is looked up by: its class, or with its process for a class many apps share (WindowApps.qml)
    function windowId(ipc: var): string {
        return windowApps.item?.windowId(ipc) ?? ipc?.class ?? "";
    }

    GlobalShortcut {
        appid: "switcher"
        name: "next"
        onPressed: root.step(1)
    }

    GlobalShortcut {
        appid: "switcher"
        name: "prev"
        onPressed: root.step(-1)
    }

    GlobalShortcut {
        appid: "switcher"
        name: "windows-next"
        onPressed: root.stepWindows(1)
    }

    GlobalShortcut {
        appid: "switcher"
        name: "windows-prev"
        onPressed: root.stepWindows(-1)
    }

    GlobalShortcut {
        appid: "switcher"
        name: "commit"
        // Sent when Super or Alt is let go (user/keys.lua's key hook, as a global shortcut): handled as a press or a release
        onPressed: if (root.mode !== "assist") root.commit()
        onReleased: if (root.mode !== "assist") root.commit()
    }

    // The same from scripts: qs -c switcher ipc call switcher next|prev|commit|cancel
    IpcHandler {
        target: "switcher"

        function next(): void {
            root.step(1);
        }
        function prev(): void {
            root.step(-1);
        }
        function commit(): void {
            root.commit();
        }
        function cancel(): void {
            root.open = false;
        }
    }

    // Keep window positions fresh (same events Caelestia listens to)
    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (n.endsWith("v2"))
                return;
            if (n === "custom" && event.data.startsWith("agros_assist ")) {
                Hyprland.refreshToplevels();
                root.assist(event.data.split(" "));
                return;
            }
            if (["openwindow", "closewindow", "movewindow", "activewindow", "windowtitle", "changefloatingmode", "fullscreen"].includes(n))
                Hyprland.refreshToplevels();
            if (["workspace", "focusedmon", "moveworkspace", "openwindow", "closewindow", "movewindow"].includes(n))
                Hyprland.refreshWorkspaces();
        }
    }

    Component.onCompleted: {
        Hyprland.refreshToplevels();
        Hyprland.refreshWorkspaces();
        Hyprland.refreshMonitors();
    }

    PanelWindow {
        id: win

        // (width and height of its mode, swapped on a screen turned sideways)
        readonly property bool turned: (root.monitor?.lastIpcObject?.transform ?? 0) % 2 === 1
        readonly property real monW: root.monitor ? (turned ? root.monitor.height : root.monitor.width) / root.monitor.scale : 1920
        readonly property real monH: root.monitor ? (turned ? root.monitor.width : root.monitor.height) / root.monitor.scale : 1080
        readonly property int spacing: 16
        // Previews as big as fit on the screen (Snap Assist: in its half), at most 300 px wide
        readonly property real availW: root.mode === "assist" && root.assistArea ? root.assistArea.width : monW
        readonly property real cardW: Math.min(300, (availW * 0.9 - 48 - (root.cards.length - 1) * spacing) / Math.max(1, root.cards.length))
        readonly property real scaleF: cardW / monW

        screen: Quickshell.screens.find(s => s.name === root.monitor?.name) ?? Quickshell.screens[0]
        visible: root.open
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "workspace-switcher"
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        color: "transparent"

        // Click outside the panel: cancel
        MouseArea {
            anchors.fill: parent
            onClicked: root.open = false
        }

        Item {
            focus: true
            // Releasing Super (workspaces) or Alt (windows) picks (user/keys.lua's key hook does too; whichever comes first)
            Keys.onReleased: event => {
                if (root.mode === "windows" ? event.key === Qt.Key_Alt : root.mode === "workspaces" && (event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R || event.key === Qt.Key_Meta))
                    root.commit();
            }
            Keys.onEscapePressed: root.open = false
            Keys.onReturnPressed: root.commit()
            Keys.onLeftPressed: root.move(-1)
            Keys.onRightPressed: root.move(1)
        }

        // Snap Assist: the empty half, faintly (as Windows shows it)
        Rectangle {
            readonly property var a: root.assistArea

            visible: root.mode === "assist" && a !== null
            x: a?.x ?? 0
            y: a?.y ?? 0
            width: a?.width ?? 0
            height: a?.height ?? 0
            radius: 16
            color: Qt.alpha(root.c("surface"), 0.25)
            border.color: Qt.alpha(root.c("outlineVariant"), 0.6)
            border.width: 1
        }

        Rectangle {
            id: panel

            readonly property var a: root.mode === "assist" ? root.assistArea : null

            // (in the middle of the screen; Snap Assist's, of its half)
            x: a ? a.x + (a.width - width) / 2 : (parent.width - width) / 2
            y: a ? a.y + (a.height - height) / 2 : (parent.height - height) / 2
            implicitWidth: row.implicitWidth + 48
            implicitHeight: row.implicitHeight + 48
            radius: 28
            color: Qt.alpha(root.c("surfaceContainer"), 0.92)
            border.color: Qt.alpha(root.c("outlineVariant"), 0.6)
            border.width: 1

            // Swallow clicks on the panel itself (not a cancel)
            MouseArea {
                anchors.fill: parent
            }

            RowLayout {
                id: row

                anchors.centerIn: parent
                spacing: win.spacing

                // (kept per workspace as cards go, like Alt+Tab's: a plain list rebuilt every live picture at once,
                // what crashed Caelestia's shell)
                Repeater {
                    model: ScriptModel {
                        values: root.open && root.mode === "workspaces" ? root.cards : []
                    }

                    ColumnLayout {
                        id: card

                        required property int modelData
                        required property int index
                        readonly property bool isSelected: index === root.selected
                        readonly property var wins: root.windowsIn(modelData)
                        // The previewed workspace: this column on the screen the switcher is on (minimised windows
                        // aren't on it: they only show as icons)
                        readonly property var shown: wins.filter(t => root.wsOf(t)?.id > 0 && (t.lastIpcObject?.monitor ?? t.workspace?.monitor?.id) === root.monitor?.id)

                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: win.cardW + 8
                            Layout.preferredHeight: win.monH * win.scaleF + 8
                            radius: 18
                            color: "transparent"
                            // Picked: the full colour; under the mouse only: a faint one
                            border.color: card.isSelected ? root.c("primary") : cardMouse.containsMouse || cardClose.hovered ? Qt.alpha(root.c("primary"), 0.35) : "transparent"
                            border.width: 3

                            Behavior on border.color {
                                ColorAnimation { duration: 40 }
                            }

                            ClippingRectangle {
                                anchors.fill: parent
                                anchors.margins: 4
                                radius: 14
                                color: root.c("surfaceContainerHighest")

                                Image {
                                    property string failedFor

                                    anchors.fill: parent
                                    // A video wallpaper (Caelestia's coming ones) isn't a picture: its still that
                                    // Caelestia keeps instead (for that one only: a new wallpaper's tried first)
                                    source: failedFor === root.wallpaper ? `file://${root.home}/.local/state/caelestia/wallpaper/thumbnail.jpg` : root.wallpaper
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize.width: 400
                                    asynchronous: true
                                    cache: true
                                    onStatusChanged: if (status === Image.Error) failedFor = root.wallpaper
                                }

                                // Floating windows last, so they're drawn on top like on screen. Kept per window as the
                                // list changes (each title change refreshes it): rebuilding every live picture at once
                                // is what crashed Caelestia's shell
                                Repeater {
                                    model: ScriptModel {
                                        values: card.shown.slice().sort((a, b) => (a.lastIpcObject.floating ? 1 : 0) - (b.lastIpcObject.floating ? 1 : 0))
                                        objectProp: "address"
                                    }

                                    ScreencopyView {
                                        required property var modelData
                                        readonly property var ipc: modelData.lastIpcObject

                                        x: (ipc.at[0] - (root.monitor?.x ?? 0)) * win.scaleF
                                        y: (ipc.at[1] - (root.monitor?.y ?? 0)) * win.scaleF
                                        width: ipc.size[0] * win.scaleF
                                        height: ipc.size[1] * win.scaleF
                                        captureSource: modelData.wayland
                                        live: root.open
                                    }
                                }
                            }

                            MouseArea {
                                id: cardMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.selected = card.index;
                                    root.commit();
                                }
                            }

                            // (none on an empty workspace, or with no other workspace's windows to join)
                            CloseButton {
                                id: cardClose

                                shown: (card.isSelected || cardMouse.containsMouse) && root.movableIn(card.modelData) && root.cards.some(c => c !== card.modelData && root.movableIn(c))
                                onClicked: root.cleanWorkspace(card.modelData)
                            }
                        }

                        // Number and app icons, grouped in the middle under the preview
                        Row {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 6

                            Rectangle {
                                implicitWidth: 26
                                implicitHeight: 26
                                radius: 13
                                color: card.isSelected ? root.c("primary") : root.c("surfaceContainerHighest")

                                Text {
                                    anchors.centerIn: parent
                                    text: card.modelData
                                    font.family: root.bodyFont
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: card.isSelected ? root.c("onPrimary") : root.c("onSurface")
                                }
                            }

                            Repeater {
                                // One icon per app, at most six, and no more than fit under its card (26 px for the
                                // number, 28 an icon): wider, the cards ran off the screen
                                model: [...new Set(card.wins.map(t => root.windowId(t.lastIpcObject)))].slice(0, Math.max(0, Math.min(6, Math.floor((win.cardW + 8 - 26) / 28))))

                                IconImage {
                                    required property string modelData

                                    anchors.verticalCenter: parent?.verticalCenter
                                    implicitSize: 22
                                    // Looked up again once the app list has loaded (it loads in the background)
                                    source: root.iconFor(modelData, DesktopEntries.applications.values.length)
                                }
                            }
                        }
                    }
                }

                // Alt+Tab: one card per window, in the same frame as a workspace's
                Repeater {
                    // (kept per window as windows close: see the toplevels Connections above)
                    model: ScriptModel {
                        values: root.open && root.mode !== "workspaces" ? root.cards : []
                        objectProp: "address"
                    }

                    ColumnLayout {
                        id: wcard

                        required property var modelData
                        required property int index
                        readonly property bool isSelected: index === root.selected
                        readonly property var ipc: modelData?.lastIpcObject ?? ({})
                        readonly property bool minimised: (root.wsOf(modelData)?.id ?? 0) < 1
                        // The frame takes the window's shape, within the space a workspace card has
                        readonly property real aspect: Math.max(1, ipc.size?.[0] ?? 1) / Math.max(1, ipc.size?.[1] ?? 1)
                        readonly property real frameW: Math.min(win.cardW, win.monH * win.scaleF * aspect)
                        readonly property real frameH: frameW / aspect

                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: wcard.frameW + 8
                            Layout.preferredHeight: wcard.frameH + 8
                            Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
                            radius: 18
                            color: "transparent"
                            // Picked: the full colour; under the mouse only: a faint one
                            border.color: wcard.isSelected ? root.c("primary") : wcardMouse.containsMouse || wcardClose.hovered ? Qt.alpha(root.c("primary"), 0.35) : "transparent"
                            border.width: 3

                            Behavior on border.color {
                                ColorAnimation { duration: 40 }
                            }

                            ClippingRectangle {
                                anchors.fill: parent
                                anchors.margins: 4
                                radius: 14
                                color: root.c("surfaceContainerHighest")

                                // Under the preview: what shows while a minimised window (not drawn) has none
                                IconImage {
                                    anchors.centerIn: parent
                                    implicitSize: 48
                                    source: root.iconFor(root.windowId(wcard.ipc), DesktopEntries.applications.values.length)
                                }

                                ScreencopyView {
                                    anchors.fill: parent
                                    captureSource: wcard.modelData.wayland
                                    live: root.open
                                    opacity: wcard.minimised ? 0.5 : 1
                                }
                            }

                            MouseArea {
                                id: wcardMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.selected = wcard.index;
                                    root.commit();
                                }
                            }

                            CloseButton {
                                id: wcardClose

                                shown: wcard.isSelected || wcardMouse.containsMouse
                                onClicked: root.closeWindow(wcard.modelData)
                            }
                        }

                        // App icon and title, in the middle under the preview
                        Row {
                            Layout.alignment: Qt.AlignHCenter
                            // (its floor never wider than a card: with many windows the cards ran off the screen)
                            Layout.maximumWidth: Math.max(wcard.frameW, Math.min(120, win.cardW))
                            spacing: 6

                            IconImage {
                                anchors.verticalCenter: parent.verticalCenter
                                implicitSize: 22
                                source: root.iconFor(root.windowId(wcard.ipc), DesktopEntries.applications.values.length)
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, Math.max(wcard.frameW, Math.min(120, win.cardW)) - 28)
                                text: wcard.ipc.title || wcard.ipc.class
                                elide: Text.ElideRight
                                font.family: root.bodyFont
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: wcard.isSelected ? root.c("primary") : root.c("onSurface")
                            }
                        }
                    }
                }
            }
        }
    }
}
