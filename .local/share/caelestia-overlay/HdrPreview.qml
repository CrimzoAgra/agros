// caelestia-overlay: an HDR window's preview's layer effect (the dock's, the workspace previews', window peek's): the
// window as it looks, by hdr-preview.frag (which says how; its compiled .qsb beside this), from what AgrosHdr.boost
// gives for the window

import QtQuick

ShaderEffect {
    property var hdr // (AgrosHdr.boost's)

    readonly property real saturation: hdr?.saturation ?? 1
    readonly property real gamma: hdr?.gamma ?? 2.2
    readonly property real points: hdr?.points ?? 0
    readonly property matrix4x4 tone: hdr?.tone ?? Qt.matrix4x4()

    fragmentShader: Qt.resolvedUrl("hdr-preview.frag.qsb")
}
