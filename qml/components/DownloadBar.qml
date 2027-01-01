import QtQuick 2.12
import "."

// 下载进度卡片（参考 B 站下载反馈）：状态图标 + 标题/文件名 + 百分比 + 流光进度条。
// phase: "running" | "done" | "error"
Rectangle {
    id: root
    property string title: "正在下载"
    property string detail: ""
    property real progress: 0
    property string phase: "running"
    readonly property bool running: phase === "running"
    readonly property bool done: phase === "done"
    readonly property bool failed: phase === "error"
    readonly property color accent: failed ? "#FF6B63" : (done ? Theme.cGreen : Theme.cRedHi)

    implicitWidth: 304
    implicitHeight: 50
    radius: 12
    color: "#F2131722"
    border.width: 1
    border.color: failed ? "#7A3238" : (done ? Theme.cGreenLine : Theme.cRedLine)

    Rectangle {
        id: iconBox
        x: 8; y: 8
        width: 28; height: 28; radius: 8
        color: Theme.withAlpha(root.accent, 0.16)
        border.width: 1
        border.color: Theme.withAlpha(root.accent, 0.32)
        AppIcon {
            anchors.centerIn: parent
            size: 14
            name: root.failed ? "x" : (root.done ? "check" : "download")
            color: root.accent
        }
        SequentialAnimation on opacity {
            running: root.running && !root.failed && !root.done
            loops: Animation.Infinite
            NumberAnimation { from: 1.0; to: 0.45; duration: 650; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.45; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
            onRunningChanged: if (!running) iconBox.opacity = 1.0
        }
    }

    Text {
        x: 44; y: 6
        width: parent.width - 44 - 52
        text: root.title
        color: root.done ? Theme.cGreen : (root.failed ? "#FF8E86" : Theme.cBright)
        font.pixelSize: Theme.fsBody
        font.weight: Font.Medium
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Text {
        x: 44; y: 20
        width: parent.width - 44 - 12
        text: root.detail
        color: Theme.cSub
        font.pixelSize: Theme.fsCap
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Text {
        anchors.right: parent.right
        anchors.rightMargin: 10
        y: 6
        text: Math.round(Math.max(0, Math.min(1, root.progress)) * 100) + "%"
        color: root.accent
        font.pixelSize: Theme.fsBody
        font.weight: Font.DemiBold
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
    }

    ProgressTrack {
        x: 10
        y: parent.height - 11
        width: parent.width - 20
        height: 4
        barHeight: 4
        value: root.progress
        active: root.running
        failed: root.failed
        fillFrom: root.done ? "#9BE0B1" : "#FF8578"
        fillTo: root.done ? Theme.cGreen : Theme.cRed
    }
}
