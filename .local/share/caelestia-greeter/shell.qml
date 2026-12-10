// Caelestia-style login screen for greetd, modelled on Caelestia's lock screen.
// Installed to /etc/greetd/caelestia-greeter by the agros-greeter package.
// The wallpaper and Caelestia colours are copied into theme/ by make-theme.sh at every login.
// Preview on the desktop (no logging in):
//   ~/.local/share/caelestia-greeter/make-theme.sh ~/.local/share/caelestia-greeter/theme && qs -p ~/.local/share/caelestia-greeter
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import M3Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd

ShellRoot {
    id: root

    // Colours, user and wallpaper: theme/theme.json next to this file (refreshed at every login by make-theme.sh)
    property var theme: ({})
    readonly property var c: theme.colours ?? {}
    // (theme.json is rewritten at every login; agros-greeter's install also puts the user in its env file, in case it's
    // broken)
    readonly property string user: chosenUser || theme.user || Quickshell.env("CAELESTIA_GREETER_USER") || ""
    // The people who can log in (uid 1000 and up, a login shell): with more than one, the pill by the session's
    // opens their list (in the system's account order; the wallpaper and colours stay the last one's)
    property var users: []
    property string chosenUser
    // Their full names (the account's GECOS name, its first field), by login name: shown in place of the login name
    // where there's one (the login name still the one logged in with)
    property var fullNames: ({})

    function shownName(login: string): string {
        return fullNames[login] || login;
    }

    // accounts: getent passwd's lines → the people who can log in (uid 1000 and up, a login shell), as [{ login, name }]
    // (name: the full name, "" when the account has none). (tests/greeter-users.sh runs this function)
    function accounts(text: string): var {
        return text.split("\n").map(l => l.split(":")).filter(f => {
            const uid = parseInt(f[2]);
            return f.length >= 7 && uid >= 1000 && uid < 60000 && !/(nologin|false)$/.test(f[6]);
        }).map(f => ({ login: f[0], name: f[4].split(",")[0].trim() }));
    }

    function chooseUser(name: string): void {
        if (busy || name === user || !users.includes(name))
            return;
        if (answering) { // (a prompt open for the last account: closed, not answered for the next one)
            answering = false;
            Greetd.cancelSession();
        }
        chosenUser = name;
        password = "";
        message = "";
    }
    readonly property string wallpaper: theme.wallpaper ?? `${Quickshell.shellDir}/theme/wallpaper`

    function col(name: string, fallback: string): color {
        return "#" + (c[name] ?? fallback);
    }

    readonly property color primary: col("primary", "c2c1ff")
    readonly property color secondary: col("secondary", "c6c4e0")
    readonly property color surface: col("surface", "131317")
    readonly property color surfaceContainer: col("surfaceContainer", "201f23")
    readonly property color surfaceContainerHigh: col("surfaceContainerHigh", "2a292e")
    readonly property color surfaceContainerHighest: col("surfaceContainerHighest", "353438")
    readonly property color fg: col("onSurface", "e5e1e7")
    readonly property color fgVariant: col("onSurfaceVariant", "c8c5d1")
    readonly property color error: col("error", "ffb4ab")

    // Caelestia's text font, as the desktop has it (make-theme.sh copies its three into theme.json)
    readonly property string font: theme.fonts?.body || "JetBrainsMono Nerd Font"
    readonly property string iconFont: "Material Symbols Rounded"

    // Sessions from /usr/share/wayland-sessions, the ones that work (sessionList): [{ name, exec, desktop }]
    property var sessions: [{ name: "AgrOS", exec: "uwsm start -e -D Hyprland hyprland.desktop", desktop: "Hyprland" }]
    property int sessionIdx: 0
    readonly property var session: sessions[sessionIdx] ?? sessions[0]

    property string message
    property bool busy

    // If the last session ended within 20 s of being started here, it probably failed:
    // start the next one plainly (without sending its messages to the log)
    readonly property string launchFile: `${Quickshell.env("XDG_STATE_HOME") || "/tmp"}/caelestia-greeter-last-launch`
    readonly property bool safeMode: {
        const t = parseInt(lastLaunch.text()) || 0;
        // (a launch time ahead of the clock: the clock was set back since, e.g. a boot after Windows, not a failed session)
        return Date.now() - t >= 0 && Date.now() - t < 20000;
    }
    property string password
    property bool passwordSent // this attempt's password went to its password prompt
    property string pamMessage // what PAM last said during this attempt (an account locked for N minutes...)
    property bool answering // another prompt (a code...) waits for what's typed next
    // Caps Lock on, said under the password: the keyboards' Caps Lock lights (/sys/class/leds, as the compositor sets
    // them), looked at as the screen comes up and after each key in the password
    property bool capsLock

    // capsOn: the lights' brightness values, one a line → any of them lit (tests/greeter-users.sh runs this function)
    function capsOn(text: string): bool {
        return text.split(/\s+/).some(v => parseInt(v) > 0);
    }

    Process {
        id: capsCheck

        running: true
        command: ["sh", "-c", "cat /sys/class/leds/*::capslock/brightness 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: root.capsLock = root.capsOn(text)
        }
    }

    function login(): void {
        if (busy || !password)
            return;
        if (!Greetd.available) {
            message = "Preview only: not running under greetd";
            return;
        }
        if (answering) {
            answering = false;
            busy = true;
            Greetd.respond(password);
            password = "";
            return;
        }
        // No user (theme.json broken and none in the environment): greetd can't start, and would leave it spinning
        if (!user) {
            message = "No user set: put CAELESTIA_GREETER_USER=<name> in /etc/greetd/caelestia-greeter/env (Ctrl+Alt+F2)";
            return;
        }
        busy = true;
        passwordSent = false;
        pamMessage = "";
        message = "";
        Greetd.createSession(user);
    }

    FileView {
        id: lastLaunch

        path: root.launchFile
        blockLoading: true
        blockWrites: true // written before the login screen closes: its start script reads it to tell a login from a crash
        printErrors: false
    }

    FileView {
        path: `${Quickshell.shellDir}/theme/theme.json`
        onLoaded: {
            try {
                root.theme = JSON.parse(text());
            } catch (e) {}
        }
    }

    Process {
        running: true
        command: ["getent", "passwd"]
        stdout: StdioCollector {
            onStreamFinished: {
                const list = root.accounts(text);
                const names = {};
                list.forEach(a => names[a.login] = a.name);
                root.fullNames = names;
                root.users = list.map(a => a.login);
            }
        }
    }

    Process {
        running: true
        command: ["sh", "-c", "for f in /usr/share/wayland-sessions/*.desktop; do n=$(grep -m1 '^Name=' \"$f\" | cut -d= -f2-); e=$(grep -m1 '^Exec=' \"$f\" | cut -d= -f2-); d=$(grep -m1 '^DesktopNames=' \"$f\" | cut -d= -f2- | cut -d';' -f1); printf '%s\\t%s\\t%s\\n' \"$n\" \"$e\" \"$d\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const list = root.sessionList(text);
                if (!list.length)
                    return;
                root.sessions = list;
                root.sessionIdx = 0;
            }
        }
    }

    Connections {
        target: Greetd

        function onAuthMessage(message: string, error: bool, responseRequired: bool, echoResponse: bool): void {
            // The password goes to the password prompt only (the first hidden one); any other prompt (a one-time
            // code...) is shown, and what's typed next answers it
            if (responseRequired && !echoResponse && !root.passwordSent) {
                root.passwordSent = true;
                Greetd.respond(root.password);
            } else if (responseRequired) {
                root.busy = false;
                root.answering = true;
                root.password = "";
                root.message = message;
            } else {
                root.message = message; // information too (an account locked for N minutes...)
                root.pamMessage = message;
            }
        }

        function onReadyToLaunch(): void {
            const desktop = root.session.desktop ?? "Hyprland";
            // Same as other greeters: the session's command split into words (desktop-file Exec has no quoting here)
            // systemd-cat: the session's messages go to the system log instead of showing on screen
            const cmd = root.session.exec.split(" ").filter(w => w);
            // Read before the launch time is saved: safeMode follows that file, and would compare the new time with itself
            const safe = root.safeMode;
            lastLaunch.setText(String(Date.now()));
            Greetd.launch(safe ? cmd : ["systemd-cat", "-t", "desktop-session", ...cmd], ["XDG_SESSION_TYPE=wayland", `XDG_CURRENT_DESKTOP=${desktop}`, `XDG_SESSION_DESKTOP=${desktop}`]);
        }

        function onAuthFailure(message: string): void {
            root.busy = false;
            root.answering = false;
            root.password = "";
            // PAM's reason when it gave one (a locked account: greetd's own failure text would hide it, and the right
            // password would look wrong until the lock ends)
            root.message = root.pamMessage || root.failureText(message);
            shake.restart();
        }

        function onError(error: string): void {
            root.busy = false;
            root.answering = false;
            root.message = error;
            Greetd.cancelSession();
        }
    }

    // sessionList: the sessions' lines (name, command, desktop, a tab between) as [{ name, exec, desktop }], the ones
    // that work only: started by uwsm, and another desktop's own (one no uwsm session starts). Plain Hyprland exits
    // straight away, back to this screen: left out, its uwsm twin named "AgrOS" and first. None with no command (it
    // would launch nothing). (tests/greeter-sessions.sh runs this function)
    function sessionList(text: string): var {
        const all = text.trim().split("\n").filter(l => l.includes("\t")).map(l => {
            const [name, exec, desktop] = l.split("\t");
            return { name, exec, desktop: desktop || name.split(" ")[0] };
        }).filter(x => x.exec.trim());
        const uwsm = x => x.exec.trim().startsWith("uwsm ");
        const byUwsm = all.filter(uwsm).map(x => x.desktop);
        const list = all.filter(x => uwsm(x) || !byUwsm.includes(x.desktop)).map(x => uwsm(x) && x.desktop === "Hyprland" ? { name: "AgrOS", exec: x.exec, desktop: x.desktop } : x);
        const rank = x => x.name === "AgrOS" ? 0 : uwsm(x) ? 1 : 2;
        list.sort((a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name));
        return list;
    }

    // failureText: greetd's failure text, which is PAM's raw code ("pam_authenticate: AUTH_ERR"), in words; anything
    // else as it came (tests/greeter-failure.sh runs this function)
    function failureText(message: string): string {
        const code = (message || "").replace(/^pam_[a-z_]+:\s*/, "").trim();
        const words = {
            "": "Wrong password",
            AUTH_ERR: "Wrong password",
            USER_UNKNOWN: "Wrong user or password",
            MAXTRIES: "Too many tries: wait a little, then try again",
            PERM_DENIED: "This account isn't allowed to log in here",
            ACCT_EXPIRED: "This account has expired",
            NEW_AUTHTOK_REQD: "The password has expired: change it in a text console (Ctrl+Alt+F2)",
            AUTHTOK_EXPIRED: "The password has expired: change it in a text console (Ctrl+Alt+F2)",
            AUTHINFO_UNAVAIL: "The password couldn't be checked",
            CRED_INSUFFICIENT: "The password couldn't be checked"
        };
        return words[code] ?? message;
    }

    // Entrance, macOS-like: the password pill comes down onto the screen from in front of it (bigger and out of focus,
    // as if close to you, shrinking and sharpening into place, slowing gradually), then the rest in turn from the centre
    // outward. Element n moves while intro goes from n * 0.25 to n * 0.25 + 1 (introT: its own 0 to 1). Started once
    // the wallpaper is there (the screen is showing by then), at most 1.5 s in without one. The lock screen has the
    // same motion (lock_intro in caelestia-overlay/patch.py): change both together
    property real intro: 0
    property bool introStarted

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

    function startIntro(): void {
        if (!introStarted) {
            introStarted = true;
            introAnim.start();
        }
    }

    NumberAnimation {
        id: introAnim

        target: root
        property: "intro"
        to: 5 * 0.25 + 1
        duration: 600
    }

    Timer {
        running: true
        interval: 1500
        onTriggered: root.startIntro()
    }

    FloatingWindow {
        id: win

        color: root.surface
        implicitWidth: 1920
        implicitHeight: 1080
        title: "Caelestia greeter"

        // Under greetd (cage) the window covers all monitors side by side: work out each
        // monitor's place in it. In a desktop preview the window is just one area.
        readonly property bool spansOutputs: Greetd.available
        readonly property var outputs: Quickshell.screens
        readonly property real originX: Math.min(...outputs.map(o => o.x))
        readonly property real originY: Math.min(...outputs.map(o => o.y))
        // The login card on the main screen alone (the desktop's: theme.json's, by connector and model), else on an
        // external monitor when one is connected (a docked laptop's lid may be shut, and cage still lists its panel),
        // the laptop's panel when it's alone
        // shortcut: a laptop panel as the main screen is passed over while an external one is connected (its lid may be
        // shut: cage can't say); read the lid if someone sets the panel as main on a dock
        readonly property var external: outputs.find(o => !/^(eDP|LVDS|DSI)/.test(o.name))
        readonly property var mainOutput: {
            const want = root.theme.screen;
            // (by its connector alone last: cage may give its model otherwise than Hyprland, and the card went to another)
            const found = want ? outputs.find(o => o.name === want.name && (!want.model || o.model === want.model))
                ?? outputs.find(o => !!want.model && o.model === want.model)
                ?? outputs.find(o => o.name === want.name) : null;
            return (found && !(external && /^(eDP|LVDS|DSI)/.test(found.name)) ? found : null) ?? external ?? outputs[0];
        }

        // What it saw of the screens and where the card went, kept for a look after a login (nothing else of the login
        // screen's is left once it's closed): each screen's connector, model and place, the main one asked for, the one
        // taken
        onMainOutputChanged: if (spansOutputs)
            screensSeen.setText(JSON.stringify({
                screens: outputs.map(o => ({ name: o.name, model: o.model, x: o.x, y: o.y, width: o.width, height: o.height })),
                wanted: root.theme.screen ?? null,
                card: mainOutput?.name ?? null
            }, null, 1) + "\n")

        FileView {
            id: screensSeen

            path: `${Quickshell.env("XDG_STATE_HOME") || "/tmp"}/caelestia-greeter-screens.json`
            printErrors: false
        }

        function rectOf(o: var): rect {
            return spansOutputs && o ? Qt.rect(o.x - originX, o.y - originY, o.width, o.height) : Qt.rect(0, 0, width, height);
        }

        // Wallpaper on each monitor, blurred and dimmed like Caelestia's lock screen
        Repeater {
            model: win.spansOutputs ? win.outputs : [null]

            Item {
                id: wallArea

                required property var modelData
                readonly property rect r: win.rectOf(modelData)
                // (its own wallpaper, the Settings app's for this screen: theme.json's screens, by connector; else the main one)
                readonly property string wallpaper: (root.theme.screens ?? []).find(s => modelData && s?.name === modelData.name)?.wallpaper
                    || root.wallpaper

                x: r.x
                y: r.y
                width: r.width
                height: r.height
                clip: true

                // Made again when the screen's size changes: a screen that comes up late (an HDMI link on amdgpu) is first as
                // cage has it, unturned, and the blur kept that first size's picture: on the screen once turned, the
                // wallpaper squeezed into a part of it
                Loader {
                    readonly property string size: `${wallArea.width}x${wallArea.height}`

                    anchors.fill: parent
                    onSizeChanged: {
                        active = false;
                        active = true;
                    }

                    sourceComponent: Item {
                        Image {
                            id: wall

                            anchors.fill: parent
                            source: wallArea.wallpaper ? `file://${wallArea.wallpaper}` : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            visible: false
                            onStatusChanged: if (status === Image.Ready || status === Image.Error) root.startIntro()
                        }

                        MultiEffect {
                            anchors.fill: parent
                            source: wall
                            blurEnabled: true
                            blur: 1
                            blurMax: 64
                            blurMultiplier: 1
                            opacity: wall.status === Image.Ready ? 1 : 0

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: 600
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    color: Qt.alpha(root.surface, 0.45)
                }
            }
        }

        // The monitor the login card and buttons go on
        Item {
            id: area

            readonly property rect r: win.rectOf(win.mainOutput)

            x: r.x
            y: r.y
            width: r.width
            height: r.height
        }

        // Centre card (its background comes in with the password pill, the first element)
        Rectangle {
            id: card

            // Scale with the monitor (bigger on the laptop's high-resolution screen)
            readonly property real s: Math.max(0.7, area.height / 1300)

            anchors.centerIn: area
            implicitWidth: Math.round(560 * s)
            implicitHeight: column.implicitHeight + 72 * s
            radius: 56 * s
            color: "transparent"

            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: Qt.alpha(root.surfaceContainer, 0.82)
                opacity: root.fallOpacity(0)
                scale: root.fallScale(0)
                layer.enabled: root.introT(0) < 1
                layer.effect: MultiEffect { blurEnabled: true; blur: root.fallBlur(0); blurMax: 48 }
            }

            // Tell the start script the login screen is up once its first frame is on the screen (otherwise it falls
            // back to another one): loaded but never drawn (a GPU problem) still falls back
            Connections {
                property bool sent: false

                target: sent ? null : card.Window.window
                function onFrameSwapped(): void {
                    sent = true;
                    Quickshell.execDetached(["touch", `${Quickshell.env("XDG_RUNTIME_DIR")}/caelestia-greeter-ready`]);
                }
            }

            ColumnLayout {
                id: column

                anchors.centerIn: parent
                width: parent.width - 96 * card.s
                spacing: 18 * card.s

                // Clock: hours in primary, minutes in secondary
                Row {
                    opacity: root.fallOpacity(4)
                    scale: root.fallScale(4)
                    layer.enabled: root.introT(4) < 1
                    layer.effect: MultiEffect { blurEnabled: true; blur: root.fallBlur(4); blurMax: 48 }
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 10 * card.s

                    Text {
                        renderType: Text.NativeRendering
                        text: Qt.formatTime(clock.date, "HH")
                        color: root.primary
                        font.family: root.font
                        font.pixelSize: 150 * card.s
                        font.weight: Font.Medium
                    }

                    Text {
                        renderType: Text.NativeRendering
                        text: Qt.formatTime(clock.date, "mm")
                        color: root.secondary
                        font.family: root.font
                        font.pixelSize: 150 * card.s
                        font.weight: Font.Medium
                    }
                }

                Text {
                    renderType: Text.NativeRendering
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: -20 * card.s
                    text: Qt.formatDate(clock.date, "dddd • d MMM").toUpperCase()
                    opacity: root.fallOpacity(3)
                    scale: root.fallScale(3)
                    layer.enabled: root.introT(3) < 1
                    layer.effect: MultiEffect { blurEnabled: true; blur: root.fallBlur(3); blurMax: 48 }
                    color: root.fg
                    font.family: root.font
                    font.pixelSize: 20 * card.s
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1
                }

                // Profile picture shape
                Item {
                    opacity: root.fallOpacity(2)
                    scale: root.fallScale(2)
                    layer.enabled: root.introT(2) < 1
                    layer.effect: MultiEffect { blurEnabled: true; blur: root.fallBlur(2); blurMax: 48 }
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 28 * card.s
                    implicitWidth: 200 * card.s
                    implicitHeight: 190 * card.s

                    MaterialShape {
                        anchors.centerIn: parent
                        implicitSize: parent.implicitWidth
                        shape: MaterialShape.ClamShell
                        color: root.surfaceContainerHighest
                    }

                    Icon {
                        anchors.centerIn: parent
                        text: "person"
                        size: 96 * card.s
                        color: root.fgVariant
                    }
                }

                Text {
                    renderType: Text.NativeRendering
                    Layout.alignment: Qt.AlignHCenter
                    text: root.shownName(root.user)
                    opacity: root.fallOpacity(1)
                    scale: root.fallScale(1)
                    layer.enabled: root.introT(1) < 1
                    layer.effect: MultiEffect { blurEnabled: true; blur: root.fallBlur(1); blurMax: 48 }
                    color: root.fg
                    font.family: root.font
                    font.pixelSize: 24 * card.s
                    font.weight: Font.Medium
                }

                // Password pill
                Rectangle {
                    id: pill

                    opacity: root.fallOpacity(0)
                    scale: root.fallScale(0)
                    layer.enabled: root.introT(0) < 1
                    layer.effect: MultiEffect { blurEnabled: true; blur: root.fallBlur(0); blurMax: 48 }

                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 6 * card.s
                    implicitWidth: column.width * 0.9
                    implicitHeight: 64 * card.s
                    radius: height / 2
                    color: root.surfaceContainerHigh
                    border.width: input.activeFocus ? 2 : 0
                    border.color: Qt.alpha(root.primary, 0.6)

                    transform: Translate {
                        id: shakeT
                    }

                    SequentialAnimation {
                        id: shake

                        loops: 2
                        NumberAnimation { target: shakeT; property: "x"; to: -12; duration: 50 }
                        NumberAnimation { target: shakeT; property: "x"; to: 12; duration: 70 }
                        NumberAnimation { target: shakeT; property: "x"; to: 0; duration: 50 }
                    }

                    Icon {
                        id: lockIcon

                        anchors.left: parent.left
                        anchors.leftMargin: 22 * card.s
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.busy ? "progress_activity" : input.echoMode === TextInput.Normal ? "visibility" : "lock"
                        size: 26 * card.s
                        color: root.message ? root.error : root.fgVariant

                        RotationAnimation on rotation {
                            running: root.busy
                            from: 0
                            to: 360
                            duration: 900
                            loops: Animation.Infinite
                        }

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -8
                            cursorShape: Qt.PointingHandCursor
                            onClicked: input.echoMode = input.echoMode === TextInput.Password ? TextInput.Normal : TextInput.Password
                        }
                    }

                    TextInput {
                        id: input

                        anchors.left: lockIcon.right
                        anchors.right: enter.left
                        anchors.leftMargin: 16 * card.s
                        anchors.rightMargin: 12 * card.s
                        anchors.verticalCenter: parent.verticalCenter
                        focus: true
                        enabled: !root.busy
                        echoMode: TextInput.Password
                        passwordCharacter: "●"
                        color: root.fg
                        selectionColor: Qt.alpha(root.primary, 0.4)
                        font.family: root.font
                        font.pixelSize: 20 * card.s
                        font.letterSpacing: echoMode === TextInput.Password ? 4 : 0
                        clip: true
                        text: root.password
                        onTextEdited: {
                            root.password = text;
                            root.message = "";
                        }
                        onAccepted: root.login()
                        Keys.onReleased: capsCheck.running = true
                        Component.onCompleted: forceActiveFocus()

                        // Text cursor in the accent colour (the default one is dark, so it didn't show), blinking
                        cursorDelegate: Rectangle {
                            width: 2 * card.s
                            radius: width / 2
                            color: root.primary

                            SequentialAnimation on opacity {
                                running: input.cursorVisible
                                loops: Animation.Infinite
                                NumberAnimation { to: 1; duration: 0 }
                                PauseAnimation { duration: 530 }
                                NumberAnimation { to: 0; duration: 120 }
                                PauseAnimation { duration: 410 }
                            }
                        }

                        Text {
                            renderType: Text.NativeRendering
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !input.text
                            text: "Enter your password"
                            color: Qt.alpha(root.fgVariant, 0.7)
                            font.family: root.font
                            font.pixelSize: 20 * card.s
                        }
                    }

                    // Enter button: grey circle, becomes a primary arrow once something is typed
                    Item {
                        id: enter

                        anchors.right: parent.right
                        anchors.rightMargin: 8 * card.s
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: pill.height - 16 * card.s
                        implicitHeight: implicitWidth

                        MaterialShape {
                            anchors.fill: parent
                            implicitSize: parent.implicitWidth
                            color: root.password ? root.primary : root.surfaceContainerHighest
                            shape: root.password ? MaterialShape.Arrow : MaterialShape.Circle
                            rotation: 90
                            scale: !root.password ? 1 : enterMouse.pressed ? 0.75 : enterMouse.containsMouse ? 0.95 : 0.85

                            Behavior on color {
                                ColorAnimation {
                                    duration: 200
                                }
                            }

                            Behavior on scale {
                                NumberAnimation {
                                    duration: 200
                                    easing.type: Easing.OutBack
                                }
                            }
                        }

                        Icon {
                            anchors.centerIn: parent
                            text: "arrow_forward"
                            size: 26 * card.s
                            color: root.fgVariant
                            opacity: root.password ? 0 : 1

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: 150
                                }
                            }
                        }

                        MouseArea {
                            id: enterMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: root.password ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.login()
                        }
                    }
                }

                Text {
                    renderType: Text.NativeRendering
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredHeight: 22 * card.s
                    // (the error first; else Caps Lock on, in the hint's colour)
                    text: root.message || (root.capsLock ? "Caps Lock is on" : "")
                    opacity: root.fallOpacity(1)
                    scale: root.fallScale(1)
                    layer.enabled: root.introT(1) < 1
                    layer.effect: MultiEffect { blurEnabled: true; blur: root.fallBlur(1); blurMax: 48 }
                    color: root.message ? root.error : root.fgVariant
                    font.family: root.font
                    font.pixelSize: 15 * card.s
                }
            }
        }

        // Bottom bar: session on the left; sleep, restart and power off on the right
        RowLayout {
            opacity: root.fallOpacity(5)
            scale: root.fallScale(5)
            layer.enabled: root.introT(5) < 1
            layer.effect: MultiEffect { blurEnabled: true; blur: root.fallBlur(5); blurMax: 48 }
            anchors.left: area.left
            anchors.right: area.right
            anchors.bottom: area.bottom
            anchors.margins: 32 * card.s

            Pill {
                id: sessionPill

                icon: "desktop_windows"
                label: root.session.name
                trailing: root.sessions.length > 1 ? "unfold_more" : ""
                onClicked: if (root.sessions.length > 1) picker.toggle("session", sessionPill)
            }

            Pill {
                id: userPill

                // (one account left but the last one to log in deleted or renamed: its list, to pick the one left)
                visible: root.users.length > 1 || root.users.length > 0 && !root.users.includes(root.user)
                icon: "person"
                label: root.shownName(root.user)
                trailing: "unfold_more"
                onClicked: picker.toggle("user", userPill)
            }

            Item {
                Layout.fillWidth: true
            }

            // (a line moon, as the power menu's and the lock screen's sleep)
            Pill {
                icon: "bedtime"
                iconFill: 0
                onClicked: Quickshell.execDetached(["systemctl", "suspend"])
            }

            Pill {
                icon: "restart_alt"
                onClicked: Quickshell.execDetached(["systemctl", "reboot"])
            }

            Pill {
                icon: "power_settings_new"
                onClicked: Quickshell.execDetached(["systemctl", "poweroff"])
            }
        }

        // The session and account pills' lists: opened above the pill, the current one ticked; a click on one (or the
        // arrow keys and Enter) picks it, a click anywhere else or Esc closes it, and typing goes back to the password
        Item {
            id: picker

            property string kind // "session", "user", or "" when closed
            property Item pill
            property int highlighted
            readonly property var items: kind === "session" ? root.sessions.map(s => s.name) : kind === "user" ? root.users.map(u => root.shownName(u)) : []
            readonly property int current: kind === "session" ? root.sessionIdx : root.users.indexOf(root.user)

            function toggle(k: string, p: Item): void {
                if (kind === k) {
                    close();
                    return;
                }
                if (root.busy)
                    return;
                picker.kind = k;
                picker.pill = p;
                picker.highlighted = Math.max(0, picker.current);
                pickerList.forceActiveFocus();
            }
            function close(): void {
                picker.kind = "";
                input.forceActiveFocus();
            }
            function pick(i: int): void {
                if (kind === "session")
                    root.sessionIdx = i;
                else if (kind === "user")
                    root.chooseUser(root.users[i]); // (the login name: the list shows full names)
                close();
            }

            anchors.fill: parent
            visible: kind !== ""
            z: 10

            MouseArea {
                anchors.fill: parent
                onClicked: picker.close()
            }

            Rectangle {
                id: pickerList

                readonly property point at: picker.pill ? picker.pill.mapToItem(picker, 0, 0) : Qt.point(0, 0)

                x: at.x
                y: at.y - height - 10 * card.s
                width: Math.max(picker.pill?.width ?? 0, pickerColumn.implicitWidth + 16 * card.s)
                height: pickerColumn.implicitHeight + 16 * card.s
                radius: 26 * card.s
                color: Qt.alpha(root.surfaceContainer, 0.95)

                Keys.onUpPressed: picker.highlighted = Math.max(0, picker.highlighted - 1)
                Keys.onDownPressed: picker.highlighted = Math.min(picker.items.length - 1, picker.highlighted + 1)
                Keys.onReturnPressed: picker.pick(picker.highlighted)
                Keys.onEnterPressed: picker.pick(picker.highlighted)
                Keys.onEscapePressed: picker.close()
                // (a letter typed with the list open is the password's: it goes there, and the list closes)
                Keys.onPressed: e => {
                    // (printable text only, emoji included: not control keys, Delete or shortcuts)
                    if (/^[^\x00-\x1f\x7f]+$/.test(e.text) && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                        picker.close();
                        input.remove(input.selectionStart, input.selectionEnd);
                        input.insert(input.cursorPosition, e.text);
                        root.password = input.text;
                        root.message = "";
                        e.accepted = true;
                    }
                }

                // (a click between the rows doesn't close it)
                MouseArea {
                    anchors.fill: parent
                }

                ColumnLayout {
                    id: pickerColumn

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 8 * card.s
                    spacing: 2 * card.s

                    Repeater {
                        model: picker.items

                        Rectangle {
                            id: option

                            required property string modelData
                            required property int index

                            Layout.fillWidth: true
                            implicitWidth: optionRow.implicitWidth + 40 * card.s
                            implicitHeight: 44 * card.s
                            radius: height / 2
                            color: picker.highlighted === index ? Qt.alpha(root.surfaceContainerHighest, 0.95) : "transparent"

                            RowLayout {
                                id: optionRow

                                anchors.left: parent.left
                                anchors.leftMargin: 16 * card.s
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 10 * card.s

                                Icon {
                                    text: "check"
                                    size: 20 * card.s
                                    color: root.primary
                                    opacity: option.index === picker.current ? 1 : 0
                                }

                                Text {
                                    renderType: Text.NativeRendering
                                    text: option.modelData
                                    color: root.fg
                                    font.family: root.font
                                    font.pixelSize: 17 * card.s
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: picker.highlighted = option.index
                                onClicked: picker.pick(option.index)
                            }
                        }
                    }
                }
            }
        }

        SystemClock {
            id: clock

            precision: SystemClock.Minutes
        }
    }

    component Icon: Text {
        renderType: Text.NativeRendering
        property real size: 24
        property real fill: 1

        font.family: root.iconFont
        font.pixelSize: size
        font.variableAxes: ({ FILL: fill })
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
    }

    component Pill: Rectangle {
        id: pillBtn

        property string icon
        property real iconFill: 1 // (0: its outline)
        property string label
        property string trailing

        signal clicked

        implicitHeight: 52 * card.s
        implicitWidth: row.implicitWidth + (label ? 40 : 28) * card.s
        radius: height / 2
        color: mouse.containsMouse ? Qt.alpha(root.surfaceContainerHighest, 0.92) : Qt.alpha(root.surfaceContainer, 0.82)

        Behavior on color {
            ColorAnimation {
                duration: 150
            }
        }

        RowLayout {
            id: row

            anchors.centerIn: parent
            spacing: 10 * card.s

            Icon {
                text: pillBtn.icon
                fill: pillBtn.iconFill
                size: 24 * card.s
                color: root.fg
            }

            Text {
                renderType: Text.NativeRendering
                visible: !!pillBtn.label
                text: pillBtn.label
                color: root.fg
                font.family: root.font
                font.pixelSize: 17 * card.s
            }

            Icon {
                visible: !!pillBtn.trailing
                text: pillBtn.trailing
                size: 20 * card.s
                color: root.fgVariant
            }
        }

        MouseArea {
            id: mouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pillBtn.clicked()
        }
    }
}
