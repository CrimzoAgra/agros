pragma Singleton
pragma ComponentBehavior: Bound

// caelestia-overlay: AgrOS's settings for Nexus (its AgrOS pages and rows: AgrosPage.qml, AgrosRow.qml): the pages,
// their groups and settings with their current values, from dots-settings (its schema: the same as ~/.local/bin's
// dots-settings gives scripts), and each change made through it, saved one at a time, in order (dots-settings set
// --later), then applied together, as the old Settings app did: Hyprland's and the others' a moment after the last
// click; Caelestia's (a rebuild and restart of the shell, Nexus with it) once Nexus is closed (flush(), from Nexus.qml).
// A change shows at once; the whole schema is read again once the changes are all saved. A screen's new mode, scale or
// orientation is put back by itself unless kept in time (dots-settings' confirm file, followed here: Nexus's banner)

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string cli: `${Quickshell.env("HOME")}/.local/bin/dots-settings`
    property var pages: []
    // Every setting by its key (the same objects as in pages): rows look themselves up here
    property var byKey: ({})
    // (the keys on dots-settings's pages but "caelestia", which lists every Caelestia option again)
    property var listed: ({})
    // (Settings opened at a page, by its icon: Caelestia's "nexus openPage" IPC, read once by Nexus.qml; at Updates, with
    // a check's list and started or not: "nexus updates", read once by AgrosUpdates.qml)
    property string openAt
    property bool updatesStart
    property string updatesList
    property bool loaded
    property var queue: []
    // (a live slider being dragged, the screens' HDR white and black: each change applied as it comes, not 0.7 s after
    // the last one, so the screen follows the slider)
    property bool live
    property bool again
    // How the saved changes apply (dots-settings apply's): the ones waiting for the moment after the last click, and
    // the shell's restart, waiting for Nexus to close
    property var pendingApply: []
    property bool restartHeld
    // Settings opened again at this page (its icon) once that restart is done: Restart now (Nexus.qml's notice)
    property string reopenAt
    // The last change that didn't save, or didn't apply: why (shown on the page)
    property string error
    // A screen's mode, scale or orientation changed and not kept yet: when it goes back by itself (ms since the epoch,
    // 0: nothing waiting; dots-settings' timer does it, Settings open or not) and the seconds left (Nexus's banner:
    // Keep, Revert)
    property real confirmUntil
    property int confirmLeft
    function keepScreens(): void {
        confirmUntil = 0;
        Quickshell.execDetached([cli, "keep"]);
    }
    function revertScreens(): void {
        confirmUntil = 0;
        Quickshell.execDetached([cli, "revert"]);
    }

    // Recording a shortcut (AgrosKeyCapture.qml): Hyprland switches to a submap with no binds (dots-capture,
    // user/keys.lua) so every key reaches Nexus; Esc there switches back too. capture: { key, modifier } of the setting
    // A screen's HDR being calibrated (AgrosHdrCalibrate.qml, over the whole of that screen): { key: the row's that
    // started it (screens.<id>.peak or .floor), screen: its connector's name, step: "white" or "black" }
    // hdrCalOpen: its window there. hdrCal is left as it was on closing: the window follows it, and with it gone went to
    // the first screen (the other monitor) for a moment before it was destroyed
    property var hdrCal: null
    property bool hdrCalOpen
    function startHdrCal(key: string): void {
        const s = byKey[key];
        if (s?.calibrate && s.screen) {
            hdrCal = { key, screen: s.screen, step: s.calibrate };
            hdrCalOpen = true;
        }
    }
    function endHdrCal(): void {
        hdrCalOpen = false;
        // (the pattern taken off, and again half a second on, once a level still on its way as the window closed is done:
        // up to 10 s, its two hyprctl calls' limits; a fixed half second let a slower one put the 10 000-nit box back)
        Quickshell.execDetached(["sh", "-c", '"$0" hide; i=0; while pgrep -f "[h]dr-pattern show" >/dev/null && [ $i -lt 20 ]; do sleep 0.5; i=$((i + 1)); done; sleep 0.5; "$0" hide',
            `${Quickshell.env("HOME")}/.local/bin/hdr-pattern`]);
    }

    property var capture: null
    property string captureHint // why the last keys weren't taken
    function startCapture(key: string, modifier: bool): void {
        captureHint = "";
        capture = { key, modifier };
        Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.submap(\"dots-capture\")"]);
    }
    function endCapture(keys: string): void {
        Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.submap(\"reset\")"]);
        const now = Array.from(byKey[capture?.key]?.value ?? []);
        if (keys && capture && !now.includes(keys))
            set(capture.key, [...now, keys]);
        capture = null;
    }

    function modifiers(m: int): var {
        return [[Qt.MetaModifier, "SUPER"], [Qt.ControlModifier, "CTRL"], [Qt.AltModifier, "ALT"], [Qt.ShiftModifier, "SHIFT"]].filter(([bit]) => m & bit).map(([, name]) => name);
    }
    // A key as Hyprland names it (xkb names, any case); one with no name here by its code (code:N)
    function keyName(event: var): string {
        const k = event.key;
        if ((k >= Qt.Key_A && k <= Qt.Key_Z) || (k >= Qt.Key_0 && k <= Qt.Key_9))
            return String.fromCharCode(k);
        if (k >= Qt.Key_F1 && k <= Qt.Key_F35)
            return "F" + (k - Qt.Key_F1 + 1);
        // Keys Shift doesn't change: by name, as Caelestia's own shortcuts are (so a clash with them shows)
        const keys = {
            [Qt.Key_Tab]: "Tab", [Qt.Key_Backtab]: "Tab", [Qt.Key_Space]: "Space", [Qt.Key_Return]: "Return",
            [Qt.Key_Escape]: "Escape", [Qt.Key_Backspace]: "BackSpace", [Qt.Key_Delete]: "Delete", [Qt.Key_Insert]: "Insert",
            [Qt.Key_Home]: "Home", [Qt.Key_End]: "End", [Qt.Key_PageUp]: "Page_Up", [Qt.Key_PageDown]: "Page_Down",
            [Qt.Key_Left]: "Left", [Qt.Key_Right]: "Right", [Qt.Key_Up]: "Up", [Qt.Key_Down]: "Down", [Qt.Key_Print]: "Print",
            [Qt.Key_Pause]: "Pause"
        };
        if (keys[k])
            return keys[k];
        // With Shift or AltGr, Qt names the symbol it types (Shift+7 is "/" on some layouts) but Hyprland matches the key
        // itself: the number row by its digit (codes 10-19, as Caelestia's SUPER + SHIFT + 1...), any other by its code
        if (event.modifiers & (Qt.ShiftModifier | Qt.GroupSwitchModifier)) {
            const code = event.nativeScanCode;
            return code >= 10 && code <= 19 ? String((code - 9) % 10) : `code:${code}`;
        }
        const names = {
            [Qt.Key_Minus]: "Minus", [Qt.Key_Equal]: "Equal", [Qt.Key_Comma]: "Comma", [Qt.Key_Period]: "Period",
            [Qt.Key_Slash]: "Slash", [Qt.Key_Backslash]: "Backslash"
        };
        return names[k] ?? `code:${event.nativeScanCode}`;
    }
    function isModifierKey(k: int): bool {
        return [Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Shift].includes(k);
    }
    // How a shortcut shows: "SUPER + SHIFT + Page_Down" -> "Super + Shift + Page Down", "mouse:272" -> "Left mouse button"
    function pretty(keys: string): string {
        const names = { SUPER: "Super", CTRL: "Ctrl", ALT: "Alt", SHIFT: "Shift", SUPER_L: "Super", mouse_down: "Scroll down", mouse_up: "Scroll up", TAB: "Tab", "mouse:272": "Left mouse button", "mouse:273": "Right mouse button", "mouse:274": "Middle mouse button" };
        return keys.split(/\s*\+\s*/).map(p => names[p] ?? p.replace(/_/g, " ")).join(" + ");
    }
    // Shortcuts used by more than one action: normalised shortcut -> the labels using it
    function norm(keys: string): string {
        const parts = keys.split(/\s*\+\s*/).map(p => p.toLowerCase());
        return [...parts.slice(0, -1).sort(), parts[parts.length - 1]].join("+");
    }
    readonly property var usage: {
        const used = {};
        const add = (k, label) => (used[norm(k)] = used[norm(k)] ?? []).push(label);
        for (const key in byKey) {
            const s = byKey[key];
            if (s.type === "keys")
                for (const k of s.value ?? [])
                    // A "modifier + 0-9" one takes those ten keys
                    s.modifier ? [..."1234567890"].forEach(d => add(`${k} + ${d}`, s.label)) : add(k, s.label);
        }
        return used;
    }

    function page(id: string): var {
        return pages.find(p => p.id === id) ?? null;
    }

    // Whether Nexus's nav search finds a page (PageRegistry's): what's typed in its name, what it's about, or one of
    // AgrOS's settings on it (its agros: dots-settings's pages shown there), by what the search's results find it by
    // (AgrosSearch.qml: its key too, "gaps" for the Windows gaps, so the page its result is on stays in the list)
    function matches(nav: var, text: string): bool {
        const q = text.trim().toLowerCase();
        const has = t => String(t ?? "").toLowerCase().includes(q);
        return !q || has(nav.label) || has(nav.description) || (nav.agros ?? []).some(id => (page(id)?.groups ?? []).some(g => (g.settings ?? []).some(s => has(s.label) || has(s.description) || has(s.key))));
    }

    function reload(): void {
        if (schema.running)
            again = true;
        else
            schema.running = true;
    }

    // The values read again (Nexus, every few seconds while it's open: dots-settings now, a fraction of the schema's
    // work): one changed elsewhere (a shortcut key, the bar's menu, another Settings window) shows as it is; a setting
    // come or gone (a screen plugged in, an app's autostart entry) reads the whole schema again. Not while a change made
    // here is on its way (its old value would show again for a moment), nor while a shortcut is being recorded
    function refresh(): void {
        confirmFile.reload();
        if (!loaded || schema.running || now.running || setter.running || applier.running || applyTimer.running || queue.length || capture)
            return;
        now.running = true;
    }

    function set(key: string, value: var): void {
        const s = byKey[key];
        // (a new object, as now's: changed in place, a row's binding got the same one back and its value stayed the
        // old one till the schema was read again, so a quick second change back to it was taken as no change)
        if (s) {
            byKey[key] = Object.assign({}, s, { value });
            root.byKeyChanged();
        }
        error = "";
        queue = [...queue, [key, JSON.stringify(value)]];
        next();
    }

    // Nexus closed: the shell's restart, if a change needs it (detached: it ends this shell, and what this shell started).
    // A change still being saved then (a text field's, saved as Settings closed): after it, its answer read (flushWanted)
    property bool flushWanted
    function flush(): void {
        if (setter.running || queue.length) {
            flushWanted = true;
            return;
        }
        flushWanted = false;
        applyTimer.stop();
        const hows = [...pendingApply.filter(h => h !== "caelestia"), ...(restartHeld || pendingApply.includes("caelestia") ? ["caelestia"] : [])];
        const at = hows.includes("caelestia") ? reopenAt : "";
        pendingApply = [];
        restartHeld = false;
        reopenAt = "";
        if (hows.length)
            Quickshell.execDetached(["sh", "-c", 'c=$1 at=$2; shift 2; for h; do "$c" apply "$h"; done; [ -z "$at" ] || qs -c caelestia ipc call nexus openPage "$at"', "sh", cli, at, ...hows]);
    }

    function next(): void {
        if (setter.running || !queue.length)
            return;
        setter.command = [cli, "set", queue[0][0], queue[0][1], "--later"];
        queue = queue.slice(1);
        setter.running = true;
    }

    onPagesChanged: {
        const m = {};
        for (const p of pages)
            for (const g of p.groups ?? [])
                for (const s of g.settings ?? [])
                    m[s.key] = m[s.key] ?? s; // (the first: "caelestia", every option again, names them by their path only)
        byKey = m;
        const l = {};
        for (const p of pages)
            if (p.id !== "caelestia")
                for (const g of p.groups ?? [])
                    for (const s of g.settings ?? [])
                        l[s.key] = true;
        listed = l;
    }

    Process {
        id: schema

        command: [root.cli, "schema"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.pages = JSON.parse(text).pages ?? [];
                    root.loaded = true;
                } catch (e) {
                    console.warn(`AgrOS settings: the schema didn't read: ${e}`);
                }
            }
        }
        onExited: {
            if (root.again) {
                root.again = false;
                running = true;
            }
        }
    }

    Process {
        id: now

        command: [root.cli, "now"]
        stdout: StdioCollector {
            onStreamFinished: {
                let values;
                try {
                    values = JSON.parse(text);
                } catch (e) {
                    return;
                }
                // (a change made here meanwhile: this reading is older than it)
                if (setter.running || root.queue.length || applyTimer.running)
                    return;
                // (the shortcuts no one can change, binds.*, aren't in it)
                const known = Object.keys(root.byKey).filter(k => !root.byKey[k].readonly);
                if (known.some(k => !(k in values)) || Object.keys(values).some(k => !(k in root.byKey)))
                    return root.reload();
                // (a new object for each one changed: a row follows its setting, not what's inside it)
                let changed = false;
                for (const k of known)
                    if (JSON.stringify(root.byKey[k].value) !== JSON.stringify(values[k])) {
                        root.byKey[k] = Object.assign({}, root.byKey[k], { value: values[k] });
                        changed = true;
                    }
                if (changed)
                    root.byKeyChanged();
            }
        }
    }

    Process {
        id: setter

        stderr: StdioCollector {
            id: setterErr
        }
        // (its last line: how to apply it; a set command's own output comes before it)
        stdout: StdioCollector {
            onStreamFinished: {
                const how = text.trim().split("\n").pop();
                if (how === "caelestia")
                    root.restartHeld = true;
                else if (how && !root.pendingApply.includes(how))
                    root.pendingApply = [...root.pendingApply, how];
            }
        }
        onExited: code => {
            if (code !== 0) {
                root.error = setterErr.text.trim().split("\n").pop() || "A change couldn't be saved";
                console.warn(`AgrOS settings: ${command.slice(1).join(" ")} failed: ${setterErr.text}`);
            }
            if (!root.queue.length) {
                // (not while a live slider is dragged: the settings read again at each step; once it's let go)
                if (!root.live)
                    root.reload();
                applyTimer.restart();
                // (Settings closed meanwhile: its flush now, once this one's answer is in)
                if (root.flushWanted)
                    Qt.callLater(root.flush);
            }
            root.next();
        }
    }

    Timer {
        id: applyTimer

        interval: root.live ? 120 : 700
        onTriggered: {
            if (setter.running || applier.running || root.queue.length) {
                restart();
                return;
            }
            if (!root.pendingApply.length)
                return;
            applier.command = ["sh", "-c", 's=0; for h; do "$0" apply "$h" || s=1; done; exit $s', root.cli, ...root.pendingApply];
            root.pendingApply = [];
            applier.running = true;
        }
    }

    Process {
        id: applier

        stderr: StdioCollector {
            id: applierErr
        }
        onExited: code => {
            if (code !== 0)
                root.error = applierErr.text.trim().split("\n").pop() || "A change couldn't be applied";
            confirmFile.reload(); // (a screen's change applied: its time started)
        }
    }

    // (read when a change applies, every few seconds while Nexus is open and as the time runs out, not only on a
    // change of the file: one that isn't there yet can't be watched)
    FileView {
        id: confirmFile

        path: `${Quickshell.env("HOME")}/.local/state/agros/screen-confirm.json`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                root.confirmUntil = (JSON.parse(text()).deadline ?? 0) * 1000;
            } catch (e) {
                root.confirmUntil = 0;
            }
        }
        onLoadFailed: root.confirmUntil = 0
    }

    Timer {
        running: root.confirmUntil > 0
        repeat: true
        triggeredOnStart: true
        interval: 250
        onTriggered: {
            root.confirmLeft = Math.max(0, Math.ceil((root.confirmUntil - Date.now()) / 1000));
            if (!root.confirmLeft)
                confirmFile.reload(); // (put back by now: gone)
        }
        onRunningChanged: if (!running)
            root.confirmLeft = 0
    }

    Timer {
        running: !!root.capture
        interval: 20000 // given up on: the binds come back
        onTriggered: root.endCapture("")
    }

    Component.onCompleted: reload()
}
