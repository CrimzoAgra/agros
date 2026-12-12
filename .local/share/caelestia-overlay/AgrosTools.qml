pragma ComponentBehavior: Bound

// caelestia-overlay: AgrOS's page of Nexus: its own actions, out of the app menu (their entries there hidden, NoDisplay,
// and started from here by them): save and restore your accounts, the hardware apps (an admin's (wheel) alone: another
// account can't sudo, and its terminal only failed), the manual

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    property bool admin
    readonly property var actions: [
        { entry: "agros-save-accounts", icon: "save", title: "Save accounts to a pen drive", text: "Your logins, keys and browser profile, encrypted on a USB stick, before reinstalling" },
        { entry: "agros-restore-accounts", icon: "restore", title: "Restore accounts", text: "Back from your pen drive, after installing" },
        { entry: "agros-hardware-apps", icon: "memory", title: "Install hardware apps", text: "The apps for the devices plugged in (Razer, Logitech, Moza, tablets), and VMware if you want it", admin: true },
        { entry: "agros-manual", icon: "menu_book", title: "AgrOS manual", text: "How AgrOS works, online" }
    ].filter(a => !a.admin || admin)

    title: "AgrOS"

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Process {
            running: true
            command: ["id", "-nG"]
            stdout: StdioCollector {
                onStreamFinished: root.admin = ` ${text.trim()} `.includes(" wheel ")
            }
        }

        Repeater {
            model: root.actions

            ConnectedRect {
                id: action

                required property var modelData
                required property int index

                Layout.fillWidth: true
                first: index === 0
                last: index === root.actions.length - 1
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
                            text: action.modelData.text
                            color: Colours.palette.m3outline
                            font: Tokens.font.label.small
                            wrapMode: Text.Wrap
                        }
                    }

                    IconTextButton {
                        type: ButtonBase.Tonal
                        text: "Open"
                        icon: "open_in_new"
                        onClicked: Quickshell.execDetached(["gtk-launch", action.modelData.entry])
                    }
                }
            }
        }
    }
}
