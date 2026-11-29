pragma ComponentBehavior: Bound

// caelestia-overlay: a screen's HDR calibrated as a game does it (AgrosSettings.hdrCal, started by the Calibrate button
// of a screen's White or Black row, AgrosRow.qml), on the whole of that screen, over everything: a box in its middle
// with the AgrOS logo, and a slider to move until the logo is barely seen.
// - White: the box at the signal's maximum, the logo at the slider's nits. It fades into the box once that passes what
//   the screen really shows: its peak.
// - Black: the box at no signal, the logo at the slider's nits. It fades once that's under the darkest the screen shows.
// The box's levels are Hyprland's doing (~/.local/bin/hdr-pattern: a screen shader, exact signal values whatever the
// desktop's brightness); this window only draws the logo's shape, bright on black, for it to go by. Done saves both
// (screens.<id>.peak and .floor: what Hyprland tells games and HDR video); Esc or Cancel leaves them as they were

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

Scope {
    LazyLoader {
        active: AgrosSettings.hdrCalOpen

        StyledWindow {
            id: win

            readonly property var cal: AgrosSettings.hdrCal
            // (the screen's two settings: the row's key without its last part)
            readonly property string prefix: (cal?.key ?? "").replace(/\.[^.]+$/, "")
            readonly property var peak: AgrosSettings.byKey[`${prefix}.peak`] ?? null
            readonly property var floor: AgrosSettings.byKey[`${prefix}.floor`] ?? null
            property string step: cal?.step ?? "white"
            // White in nits. Black as the slider's place, 0 to 1, its nits that squared (0 to 1 nit: finer near none,
            // where a screen with deep blacks tells levels apart)
            property real white: peak?.value || peak?.edid || 1000
            property real black: Math.sqrt(Math.max(0, floor?.value || floor?.edid || 0))
            // (to 0.0001 nit, the least monitors.lua takes: the slider's first step, 0.000025 nit, rounded to 0 read as not
            // calibrated, the EDID's used instead, unsaid)
            readonly property real blackNits: black > 0 ? Math.max(0.0001, Math.round(black * black * 10000) / 10000) : 0
            // (the box: about a tenth of the screen, as a peak is measured)
            readonly property int boxW: Math.round(width * 0.32)
            readonly property int boxH: Math.round(height * 0.3)
            property string problem
            // (the window at the screen's size: it opens smaller for a moment, and a pattern drawn then flickered into
            // place; and the first pattern set: the logo's shape is only shown once the shader is there to take it,
            // not plain on black for the moment before)
            readonly property bool sized: width >= screen.width - 2 && height >= screen.height - 2
            property bool ready

            function setLevel(): void {
                // (with the box's size: the window opens small and grows, and a level drawn then stayed a small square
                // in the logo's middle until the slider moved)
                pattern.wanted = `${step === "white" ? `white ${Math.round(white)}` : `black ${blackNits}`} ${boxW} ${boxH}`;
                pattern.next();
            }
            function done(): void {
                AgrosSettings.set(`${prefix}.peak`, Math.round(white));
                AgrosSettings.set(`${prefix}.floor`, blackNits);
                AgrosSettings.endHdrCal();
            }
            function nudge(by: int): void {
                if (step === "white")
                    white = Math.max(whiteSlider.from, Math.min(whiteSlider.to, white + by * 10));
                else
                    black = Math.max(0, Math.min(1, black + by * 0.005));
            }

            screen: Quickshell.screens.find(s => s.name === cal?.screen) ?? Quickshell.screens[0]
            name: "hdr-calibrate"
            color: "black"
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            onStepChanged: setLevel()
            onWhiteChanged: setLevel()
            onBlackNitsChanged: setLevel()
            onBoxWChanged: setLevel()
            onBoxHChanged: setLevel()
            onSizedChanged: setLevel()
            Component.onCompleted: setLevel()

            // The pattern's level: one hdr-pattern at a time, the latest wanted once it's done
            Process {
                id: pattern

                property string wanted
                property string shown

                function next(): void {
                    if (running || wanted === shown || !win.sized)
                        return;
                    shown = wanted;
                    command = [`${Quickshell.env("HOME")}/.local/bin/hdr-pattern`, "show", win.cal?.screen ?? "", ...wanted.split(" ")];
                    running = true;
                }

                stderr: StdioCollector {
                    onStreamFinished: win.problem = text.trim().split("\n").pop().replace(/^hdr-pattern: /, "")
                }
                onExited: {
                    win.ready = true;
                    next();
                }
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: AgrosSettings.endHdrCal()
                Keys.onLeftPressed: win.nudge(-1)
                Keys.onRightPressed: win.nudge(1)
                Keys.onReturnPressed: {
                    if (win.step === "white")
                        win.step = "black";
                    else
                        win.done();
                }

                // The box (the shader's: its ground and the logo's level; here only the logo's shape on black)
                Rectangle {
                    id: box

                    anchors.centerIn: parent
                    width: win.boxW
                    height: win.boxH
                    color: "black"

                    Image {
                        visible: win.ready
                        anchors.centerIn: parent
                        height: Math.round(parent.height * 0.6)
                        width: height
                        sourceSize: Qt.size(width, height)
                        source: "file:///usr/share/icons/hicolor/scalable/apps/agros-logo.svg"
                    }
                }

                ColumnLayout {
                    anchors.top: box.bottom
                    anchors.topMargin: Tokens.spacing.large * 2
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Tokens.spacing.medium

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: win.step === "white" ? "White" : "Black"
                        color: "#e0e0e0"
                        font: Tokens.font.title.medium
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Move the slider until the logo is barely visible"
                        color: "#c0c0c0"
                        font: Tokens.font.body.large
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: win.problem || (win.step === "white" ? "The brightest this screen really shows: games and HDR video are told it" : "The darkest this screen really shows: games and HDR video are told it")
                        color: win.problem ? Colours.palette.m3error : "#808080"
                        font: Tokens.font.body.small
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: Tokens.spacing.medium

                        StyledSlider {
                            id: whiteSlider

                            visible: win.step === "white"
                            Layout.preferredWidth: 480
                            from: 200
                            to: 4000
                            stepSize: 10
                            value: win.white
                            onInteraction: v => win.white = Math.round((from + v * (to - from)) / 10) * 10
                        }

                        StyledSlider {
                            visible: win.step === "black"
                            Layout.preferredWidth: 480
                            from: 0
                            to: 1
                            stepSize: 0.005
                            value: win.black
                            onInteraction: v => win.black = Math.round(v * 200) / 200
                        }

                        StyledText {
                            Layout.preferredWidth: 110
                            text: win.step === "white" ? `${Math.round(win.white)} nits` : `${win.blackNits} nits`
                            color: "#c0c0c0"
                            font: Tokens.font.body.medium
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: Tokens.spacing.medium
                        spacing: Tokens.spacing.medium

                        TextButton {
                            text: "Cancel"
                            type: TextButton.Text
                            onClicked: AgrosSettings.endHdrCal()
                        }

                        TextButton {
                            text: win.step === "white" ? "Black" : "White"
                            type: TextButton.Tonal
                            onClicked: win.step = win.step === "white" ? "black" : "white"
                        }

                        TextButton {
                            text: "Done"
                            type: TextButton.Filled
                            onClicked: win.done()
                        }
                    }
                }
            }
        }
    }
}
