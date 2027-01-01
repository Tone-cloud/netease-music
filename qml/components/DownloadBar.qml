import QtQuick 2.12
import "."

// 下载进度卡片（参考 B 站下载反馈）：状态图标 + 标题/文件名 + 实时网速 + 百分比 + 暂停/继续 + 流光进度条。
// phase: "running" | "paused" | "done" | "error"
Rectangle {
    id: root
    property string title: "正在下载"
    property string detail: ""
    property string speedText: ""
    property real progress: 0
    property string phase: "running"
    readonly property bool running: phase === "running"
    readonly property bool paused: phase === "paused"
    readonly property bool done: phase === "done"
    readonly property bool failed: phase === "error"
    readonly property bool showPause: running || paused
    readonly property color accent: failed ? "#FF6B63"
                                           : (done ? Theme.cGreen : (paused ? Theme.cGold : Theme.cRedHi))

    signal togglePauseClicked()

    implicitWidth: 304
    implicitHeight: 50
    radius: 12
    color: "#F2131722"
    border.width: 1
    border.color: failed ? "#7A3238" : (done ? Theme.cGreenLine
                                             : (paused ? Theme.cGoldLine : Theme.cRedLine))

    Rectangle {
        id: iconBox
        x: 8; y: 8
        width: 28; height: 28; radius: 8
        color: Theme.withAlpha(root.accent, 0.16)
        border.width: 1
        border.color: Theme.withAlpha(root.accent, 0.32)
        AppIcon {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: root.paused ? 1 : 0
            size: 14
            name: root.failed ? "x" : (root.done ? "check" : (root.paused ? "play" : "download"))
            color: root.accent
            filled: root.paused
        }
        SequentialAnimation on opacity {
            running: root.running && !root.failed && !root.done
            loops: Animation.Infinite
            NumberAnimation { from: 1.0; to: 0.45; duration: 650; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.45; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
            onRunningChanged: if (!running) iconBox.opacity = 1.0
        }
    }

    // 暂停 / 继续按钮
    Rectangle {
        id: pauseBtn
        visible: root.showPause
        anchors.right: parent.right
        anchors.rightMargin: 7
        anchors.verticalCenter: parent.verticalCenter
        width: 22; height: 22; radius: 11
        color: pauseMouse.pressed ? Theme.cSurface3 : Theme.bgTertiary
        border.width: 1
        border.color: root.paused ? Theme.cGoldLine : Theme.cBorderHi
        scale: pauseMouse.pressed ? 0.92 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        AppIcon {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: root.paused ? 1 : 0
            size: 10
            name: root.paused ? "play" : "pause"
            color: root.paused ? Theme.cGold : Theme.cText
            filled: true
        }
        MouseArea {
            id: pauseMouse
            anchors.fill: parent
            anchors.margins: -5
            onClicked: root.togglePauseClicked()
        }
    }

    Text {
        x: 44; y: 6
        width: parent.width - 44 - (root.showPause ? 76 : 46)
        text: root.title
        color: root.done ? Theme.cGreen
                         : (root.failed ? "#FF8E86" : (root.paused ? Theme.cGold : Theme.cBright))
        font.pixelSize: Theme.fsBody
        font.weight: Font.Medium
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }

    // 百分比（位于暂停按钮左侧）
    Text {
        id: percentText
        anchors.right: root.showPause ? pauseBtn.left : parent.right
        anchors.rightMargin: root.showPause ? 6 : 10
        y: 6
        text: Math.round(Math.max(0, Math.min(1, root.progress)) * 100) + "%"
        color: root.accent
        font.pixelSize: Theme.fsBody
        font.weight: Font.DemiBold
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
    }

    // 明细（音质 · 文件名）
    Text {
        x: 44; y: 20
        width: parent.width - 44 - 12 - (root.showPause ? 28 : 0) - (root.speedText !== "" ? 64 : 0)
        text: root.detail
        color: root.paused ? Theme.cGold : Theme.cSub
        font.pixelSize: Theme.fsCap
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }

    // 实时网速
    Text {
        visible: root.speedText !== "" && root.showPause
        anchors.right: pauseBtn.left
        anchors.rightMargin: 6
        y: 20
        text: root.speedText
        color: root.paused ? Theme.cOff : Theme.cBlue
        font.pixelSize: Theme.fsCap
        font.weight: Font.Medium
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
        horizontalAlignment: Text.AlignRight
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
        fillFrom: root.done ? "#9BE0B1" : (root.paused ? "#F2C57A" : "#FF8578")
        fillTo: root.done ? Theme.cGreen : (root.paused ? "#D99E3F" : Theme.cRed)
    }
}
