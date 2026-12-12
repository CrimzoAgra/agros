pragma ComponentBehavior: Bound

// caelestia-overlay: the AgrOS manual, a page of Nexus: its chapters (~/.local/share/agros-manual, agros-scripts' copy of
// the repo's manual/, offline), each one's title its first line; one opened shows as text, its links to another chapter
// opening that one here, the rest in the browser

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property string dir: `${Quickshell.env("HOME")}/.local/share/agros-manual`
    property var chapters: [] // { file, title }
    property string chapter // the file open; "": the list
    property string body

    function open(link: string): void {
        const m = link.match(/^(?:\.\/)?(\d\d-[\w-]+\.md)(#.*)?$/);
        if (m) {
            chapter = m[1];
            root.flickable.contentY = 0;
        } else {
            Qt.openUrlExternally(link);
        }
    }

    title: "Manual"

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Process {
            running: true
            command: ["sh", "-c", 'cd "$0" 2>/dev/null && for f in [0-9][0-9]-*.md; do printf "%s\\t%s\\n" "$f" "$(sed -n "1s/^# //p" "$f")"; done', root.dir]
            stdout: StdioCollector {
                onStreamFinished: root.chapters = text.split("\n").filter(l => l.includes("\t")).map(l => ({
                            file: l.split("\t")[0],
                            title: l.split("\t")[1]
                        }))
            }
        }

        FileView {
            path: root.chapter ? `${root.dir}/${root.chapter}` : ""
            printErrors: false
            onLoaded: root.body = text()
        }

        StyledText {
            visible: root.chapters.length === 0
            Layout.fillWidth: true
            text: `The manual isn't installed here (${root.dir})`
            color: Colours.palette.m3outline
        }

        // The chapters
        Repeater {
            model: root.chapter ? [] : root.chapters

            NavRow {
                required property var modelData
                required property int index

                first: index === 0
                last: index === root.chapters.length - 1
                icon: "menu_book"
                text: modelData.title
                onClicked: root.open(modelData.file)
            }
        }

        // One open: back to the list, then its text
        RowButton {
            visible: !!root.chapter
            first: true
            last: true
            icon: "arrow_back"
            text: "All chapters"
            onClicked: root.chapter = ""
        }

        ConnectedRect {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            visible: !!root.chapter
            first: true
            last: true
            implicitHeight: bodyText.implicitHeight + Tokens.padding.large * 2

            StyledText {
                id: bodyText

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Tokens.padding.large
                textFormat: Text.MarkdownText
                text: root.body
                wrapMode: Text.Wrap
                onLinkActivated: link => root.open(link)

                HoverHandler {
                    cursorShape: bodyText.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor
                }
            }
        }
    }
}
