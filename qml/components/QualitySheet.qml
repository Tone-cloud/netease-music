import QtQuick 2.12
import "."

// 下载音质选择弹层：标准 128k / 较高 192k / 极高 320k。
// 由 main.qml 统一弹出：歌单批量下载、单曲下载都先经过这里。
Rectangle {
    id: sheet
    anchors.fill: parent
    color: Theme.bgOverlay
    visible: false
    z: 100

    property string title: "选择下载音质"
    property string subtitle: ""
    property string currentLevel: "standard"

    signal selected(string level)
    signal cancelled()

    readonly property var options: [
        { level: "standard", name: "标准", bitrate: "128k", desc: "省空间", icon: "music", tint: Theme.cSub },
        { level: "higher",   name: "较高", bitrate: "192k", desc: "均衡",  icon: "gauge", tint: Theme.cBlue },
        { level: "exhigh",   name: "极高", bitrate: "320k", desc: "高品质", icon: "star",  tint: Theme.cGold }
    ]

    function open(level) {
        currentLevel = (level === "higher" || level === "exhigh") ? level : "standard"
        visible = true
    }

    function close() { visible = false }

    function choose(level) {
        currentLevel = (level === "higher" || level === "exhigh") ? level : "standard"
        close()
        selected(currentLevel)
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {
            sheet.close()
            sheet.cancelled()
        }
    }

    Rectangle {
        width: 268
        height: 136
        radius: 14
        anchors.centerIn: parent
        color: Theme.bgSecondary
        border.width: 1
        border.color: Theme.border

        MouseArea { anchors.fill: parent }

        // 头部
        Item {
            id: header
            width: parent.width
            height: 30

            Rectangle { x: 12; y: 9; width: 3; height: 12; radius: 1.5; color: Theme.primary }
            Text {
                x: 20; y: 0; height: 30
                verticalAlignment: Text.AlignVCenter
                text: sheet.title
                color: Theme.cBright
                font.pixelSize: Theme.fsBody
                font.weight: Font.Medium
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            Text {
                visible: sheet.subtitle !== ""
                anchors.right: closeBtn.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, Math.min(110, implicitWidth))
                horizontalAlignment: Text.AlignRight
                text: sheet.subtitle
                color: Theme.cOff
                font.pixelSize: Theme.fsMini
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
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
                    onClicked: {
                        sheet.close()
                        sheet.cancelled()
                    }
                }
            }
            Rectangle {
                x: 0; y: parent.height - 1
                width: parent.width; height: 1
                color: Theme.withAlpha(Theme.cBorder, 0.7)
            }
        }

        // 音质选项
        Column {
            anchors.top: header.bottom
            anchors.topMargin: 4
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.right: parent.right
            anchors.rightMargin: 8
            spacing: 3

            Repeater {
                model: sheet.options
                Rectangle {
                    id: optRow
                    readonly property bool active: sheet.currentLevel === modelData.level
                    width: parent.width
                    height: 28
                    radius: 9
                    color: optMouse.pressed ? Theme.cSurface3 : (active ? Theme.cRedTint : Theme.bgTertiary)
                    border.width: 1
                    border.color: active ? Theme.cRedLine : (optMouse.pressed ? Theme.cBorderHi : Theme.border)

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: 9
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        AppIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 12
                            name: modelData.icon
                            color: optRow.active ? Theme.cRedSoft : modelData.tint
                            filled: modelData.level === "exhigh"
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.name
                            color: optRow.active ? Theme.cRedSoft : Theme.cBright
                            font.pixelSize: Theme.fsSub
                            font.weight: Font.Medium
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                        }
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: rateTxt.width + 10; height: 15; radius: 7
                            color: optRow.active ? Theme.withAlpha(Theme.primary, 0.22) : Theme.cSurface2
                            Text {
                                id: rateTxt
                                anchors.centerIn: parent
                                text: modelData.bitrate
                                color: optRow.active ? Theme.cRedSoft : Theme.cText
                                font.pixelSize: Theme.fsMini
                                font.weight: Font.Medium
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                        }
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 9
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.desc
                        color: Theme.cOff
                        font.pixelSize: Theme.fsMini
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }

                    AppIcon {
                        visible: optRow.active
                        anchors.right: parent.right
                        anchors.rightMargin: 46
                        anchors.verticalCenter: parent.verticalCenter
                        size: 11
                        name: "check"
                        color: Theme.cRedSoft
                    }

                    MouseArea {
                        id: optMouse
                        anchors.fill: parent
                        anchors.margins: 1
                        onClicked: sheet.choose(modelData.level)
                    }
                }
            }
        }
    }
}
