import QtQuick 2.12
import "."

// 定时关机弹层：选择时长（15/30/45/60/90/120 分钟）或取消，显示实时倒计时。
// 实际计时与关机由宿主 musicPlayer 定时器执行（离开插件页仍生效）。
Rectangle {
    id: sheet
    anchors.fill: parent
    color: Theme.bgOverlay
    visible: opened || opacity > 0
    opacity: opened ? 1 : 0
    z: 105

    property bool opened: false
    property bool active: false
    property int minutes: 0
    property string remainingText: ""
    property bool supported: true
    readonly property var durations: [15, 30, 45, 60, 90, 120]

    signal durationSelected(int minutes)
    signal cancelRequested()

    Behavior on opacity {
        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
    }

    function open() { opened = true }
    function close() { opened = false }

    MouseArea {
        anchors.fill: parent
        enabled: sheet.opened
        onClicked: sheet.close()
    }

    Rectangle {
        id: card
        width: 292
        height: 150
        radius: 14
        anchors.centerIn: parent
        color: Theme.bgSecondary
        border.width: 1
        border.color: Theme.border
        scale: sheet.opened ? 1.0 : 0.94
        Behavior on scale {
            NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
        }

        MouseArea { anchors.fill: parent }

        // ── 头部 ──
        Item {
            id: header
            width: parent.width
            height: 28

            Rectangle { x: 12; y: 8; width: 3; height: 12; radius: 1.5; color: Theme.primary }
            Text {
                x: 20; y: 0; height: 28
                verticalAlignment: Text.AlignVCenter
                text: "定时关机"
                color: Theme.cBright
                font.pixelSize: Theme.fsBody
                font.weight: Font.Medium
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            Rectangle {
                id: closeBtn
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: 22; height: 22; radius: 11
                color: closeMouse.pressed ? Theme.cSurface3 : Theme.bgTertiary
                border.width: 1
                border.color: closeMouse.pressed ? Theme.primary : Theme.border
                AppIcon { anchors.centerIn: parent; size: 11; name: "x"; color: Theme.cSub }
                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    anchors.margins: -4
                    onClicked: sheet.close()
                }
            }
            Rectangle {
                x: 0; y: parent.height - 1
                width: parent.width; height: 1
                color: Theme.withAlpha(Theme.cBorder, 0.7)
            }
        }

        // ── 状态行 ──
        Item {
            id: statusRow
            x: 12; y: 29
            width: parent.width - 24
            height: 22
            AppIcon {
                id: statusIcon
                anchors.verticalCenter: parent.verticalCenter
                size: 12
                name: sheet.active ? "timer" : "clock-3"
                color: !sheet.supported ? Theme.error
                       : (sheet.active ? Theme.cRedSoft : Theme.cSub)
            }
            Text {
                anchors.left: statusIcon.right
                anchors.leftMargin: 5
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: {
                    if (!sheet.supported) return "当前系统不支持定时关机"
                    if (!sheet.active) return "选择关机倒计时时长，到点自动关机"
                    if (sheet.minutes <= 0) return "播放结束后自动关机"
                    return "将在 " + (sheet.remainingText !== "" ? sheet.remainingText : (sheet.minutes + ":00")) + " 后自动关机"
                }
                color: !sheet.supported ? Theme.error
                       : (sheet.active ? Theme.cRedSoft : Theme.cSub)
                font.pixelSize: Theme.fsSub
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }

        // ── 时长选择（三列两行）──
        Grid {
            id: grid
            x: 10; y: 54
            columns: 3
            columnSpacing: 6
            rowSpacing: 6

            Repeater {
                model: sheet.durations
                Rectangle {
                    id: chip
                    readonly property bool selected: sheet.active && sheet.minutes === modelData
                    width: 86.6
                    height: 28
                    radius: 8
                    opacity: sheet.supported ? 1.0 : 0.42
                    color: selected ? Theme.cRedTint
                                    : (chipMouse.pressed ? Theme.cSurface3 : Theme.bgTertiary)
                    border.width: 1
                    border.color: selected ? Theme.cRedLine
                                           : (chipMouse.pressed ? Theme.cBorderHi : Theme.border)
                    scale: chipMouse.pressed ? 0.95 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    Text {
                        anchors.centerIn: parent
                        text: modelData + " 分钟"
                        color: chip.selected ? Theme.cRedSoft : Theme.cBright
                        font.pixelSize: Theme.fsSub
                        font.weight: chip.selected ? Font.Medium : Font.Normal
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                    MouseArea {
                        id: chipMouse
                        anchors.fill: parent
                        anchors.margins: 1
                        enabled: sheet.supported
                        onClicked: sheet.durationSelected(modelData)
                    }
                }
            }
        }

        // ── 底部：取消定时 / 提示 ──
        Item {
            x: 10; y: 121
            width: parent.width - 20
            height: 24

            Text {
                visible: !sheet.active
                anchors.centerIn: parent
                text: "重新选择时长会覆盖当前定时"
                color: Theme.cOff
                font.pixelSize: Theme.fsMini
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }

            Rectangle {
                visible: sheet.active
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: cancelRow.width + 20
                height: 24
                radius: 12
                color: cancelMouse.pressed ? Theme.withAlpha(Theme.error, 0.24) : Theme.cSurface2
                border.width: 1
                border.color: cancelMouse.pressed ? Theme.error : Theme.cBorderHi
                scale: cancelMouse.pressed ? 0.95 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                Row {
                    id: cancelRow
                    anchors.centerIn: parent
                    spacing: 4
                    AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 10; name: "x"; color: Theme.error }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "取消定时关机"
                        color: Theme.error
                        font.pixelSize: Theme.fsSub
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                }
                MouseArea {
                    id: cancelMouse
                    anchors.fill: parent
                    anchors.margins: -4
                    onClicked: sheet.cancelRequested()
                }
            }
        }
    }
}
