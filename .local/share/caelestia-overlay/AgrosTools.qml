pragma ComponentBehavior: Bound

// caelestia-overlay: AgrOS's page of Nexus, its own actions run here as Updates' is (no app or terminal of their own):
// the system check (agros-check), save and restore your accounts (agros-personal: its passphrase asked by gpg's own dialog), the hardware apps and
// VMware (agros-welcome --system / --vmware: your password asked in a dialog, askpass; an admin's (wheel) alone:
// another account can't sudo). One at a time, in a systemd unit of its own (agros-tools), not a child of Caelestia:
// closing Nexus or a shell restart doesn't stop a restore halfway. Its output goes to a log this follows; opened again,
// the page finds it running and follows it again ("== <id>", its first line, says which)

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property string logFile: `${Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"}/agros-tools.log`
    readonly property string bin: `${Quickshell.env("HOME")}/.local/bin`
    property bool admin
    property string current // the action running, or the last one run
    property bool busy
    property bool failed
    property var log: []
    property var logPending: []
    // (a property, not a child: a page has one child, its content)
    readonly property Timer logFlush: Timer {
        interval: 250
        onTriggered: {
            let log = root.log;
            for (const line of root.logPending) {
                // (the save's "1.2 GB so far…", one line updated each second: replaced, not added)
                if (/ so far…$/.test(log[log.length - 1] ?? "") && /^  \S+ \S+ (so far…|read in all)$/.test(line))
                    log = log.slice(0, -1);
                log = [...log, line];
            }
            root.log = log.slice(-400);
            root.logPending = [];
        }
    }
    readonly property var groups: [
        {
            title: "This PC",
            actions: [
                { id: "check", icon: "health_and_safety", title: "Check my system", button: "Check", args: ["agros-check"],
                    done: "Nothing wrong found", failed: "Problems found: see above",
                    text: "The desktop's settings, AgrOS's changes, what should be running, the disk's room. It also runs after each login, and only says something when it finds a problem" }
            ]
        },
        {
            title: "Your accounts",
            actions: [
                { id: "save", icon: "save", title: "Save accounts to a USB stick", button: "Save", args: ["agros-personal", "--save"],
                    text: "Your logins, keys and browser profile, encrypted on the USB stick plugged in, before reinstalling. Close your apps first; a dialog asks for the passphrase that locks it" },
                { id: "restore", icon: "restore", title: "Restore accounts", button: "Restore", args: ["agros-personal"],
                    text: "Back from your USB stick, after installing: a dialog asks for its passphrase. Lutris and Proton VPN, open in the tray only, are closed for it" }
            ]
        },
        {
            title: "Hardware",
            admin: true,
            actions: [
                { id: "hardware", icon: "memory", title: "Install hardware apps", button: "Install", args: ["agros-welcome", "--system"],
                    text: "The apps for the devices plugged in (Razer, Logitech, Moza, tablets) and the NVIDIA driver loaded early: your password asked" },
                { id: "vmware", icon: "computer", title: "VMware Workstation", button: "Install", args: ["agros-welcome", "--vmware"],
                    text: "To run other systems in a window. Built here from the AUR, a few minutes: your password asked" }
            ]
        }
    ].filter(g => !g.admin || admin)
    readonly property var currentAction: groups.reduce((all, g) => all.concat(g.actions), []).find(a => a.id === current) ?? null

    function start(action: var): void {
        current = action.id;
        log = [];
        logPending = [];
        failed = false;
        busy = true;
        runProc.args = action.args;
        runProc.running = true;
    }

    title: "AgrOS"

    // (one already running, from before the page was opened: followed)
    Component.onCompleted: {
        runProc.args = [];
        runProc.running = true;
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // (admin: this account in wheel)
        Process {
            running: true
            command: ["id", "-nG"]
            stdout: StdioCollector {
                onStreamFinished: root.admin = ` ${text.trim()} `.includes(" wheel ")
            }
        }

        Process {
            id: runProc

            property list<string> args // the action's program and arguments; none: only follow one running

            // Running: the unit active. Started: the log emptied, "== <id>" its first line, the program's output and
            // errors after it, its exit code beside it (.status). The follower ends with Caelestia (pdeathsig), its
            // tail with it (--pid); a line updated in place (\r) a line each time. Exit 100: none running (to follow)
            command: ["setpriv", "--pdeathsig", "TERM", "sh", "-c", `log=$0 id=$1; shift
                if systemctl --user is-active -q agros-tools; then :
                elif [ -n "$id" ]; then
                    echo "== $id" >"$log"; rm -f "$log.status"
                    systemd-run --user --unit=agros-tools --collect --quiet sh -c '"$@" >>"$0" 2>&1 </dev/null; echo $? >"$0.status"' "$log" "$@" ||
                        { echo "error: systemd-run failed, nothing was started"; exit 1; }
                else exit 100; fi
                tail -n +1 -F --pid=$$ "$log" 2>/dev/null | tr '\\r' '\\n' &
                while systemctl --user is-active -q agros-tools; do sleep 1; done
                sleep 1
                exit "$(cat "$log.status" 2>/dev/null || echo 1)"`,
                root.logFile, runProc.args.length ? root.current : "", ...runProc.args.map((a, i) => i ? a : `${root.bin}/${a}`)]
            stdout: SplitParser {
                onRead: line => {
                    const clean = line.replace(/\x1b\[[0-9;]*[A-Za-z]/g, "");
                    if (clean.startsWith("== ")) {
                        root.current = clean.slice(3);
                        root.busy = true;
                        return;
                    }
                    if (!clean.trim())
                        return;
                    root.logPending.push(clean);
                    if (!root.logFlush.running)
                        root.logFlush.start();
                }
            }
            onExited: code => {
                if (code === 100)
                    return;
                root.failed = code !== 0;
                root.busy = false;
                runProc.args = [];
            }
        }

        Repeater {
            model: root.groups

            ColumnLayout {
                id: group

                required property var modelData
                required property int index

                Layout.fillWidth: true
                spacing: Tokens.spacing.extraSmall / 2

                SectionHeader {
                    first: group.index === 0
                    text: group.modelData.title
                }

                Repeater {
                    model: group.modelData.actions

                    ConnectedRect {
                        id: action

                        required property var modelData
                        required property int index

                        Layout.fillWidth: true
                        first: index === 0
                        last: index === group.modelData.actions.length - 1
                        implicitHeight: row.implicitHeight + Tokens.padding.medium * 2

                        RowLayout {
                            id: row

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Tokens.padding.largeIncreased
                            anchors.rightMargin: Tokens.padding.largeIncreased
                            spacing: Tokens.spacing.medium

                            MaterialIcon {
                                text: action.modelData.icon
                                color: Colours.palette.m3onSurfaceVariant
                                fontStyle: Tokens.font.icon.medium
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                StyledText {
                                    Layout.fillWidth: true
                                    text: action.modelData.title
                                    font: Tokens.font.body.small
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.current === action.modelData.id && root.busy ? "Running… (below)" : action.modelData.text
                                    color: Colours.palette.m3outline
                                    font: Tokens.font.label.small
                                    wrapMode: Text.Wrap
                                }
                            }

                            IconTextButton {
                                type: ButtonBase.Tonal
                                text: action.modelData.button
                                icon: action.modelData.icon
                                disabled: root.busy
                                onClicked: root.start(action.modelData)
                            }
                        }
                    }
                }
            }
        }

        // The action's output, as it goes, and how it ended
        SectionHeader {
            visible: root.busy || root.log.length > 0
            text: root.currentAction?.title ?? "Running"
        }

        ConnectedRect {
            Layout.fillWidth: true
            visible: root.busy || root.log.length > 0
            first: true
            last: true
            implicitHeight: 320

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: root.busy ? "Running… you can close Settings: it carries on" : root.failed ? root.currentAction?.failed ?? "It didn't finish: see why above" : root.currentAction?.done ?? "Done"
                    color: root.failed && !root.busy ? Colours.palette.m3error : Colours.palette.m3primary
                    font: Tokens.font.body.small
                }

                StyledListView {
                    id: logView

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: root.log
                    onCountChanged: positionViewAtEnd()

                    delegate: StyledText {
                        required property string modelData

                        width: logView.width
                        text: modelData
                        wrapMode: Text.WrapAnywhere
                        font: Tokens.font.mono.small
                        color: /^!!|(^|\s)error:|couldn't|^Not |^Close these/i.test(modelData) ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                    }
                }
            }
        }
    }
}
