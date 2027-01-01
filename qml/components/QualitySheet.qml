import QtQuick 2.12
import "."
import "Format.js" as Fmt

// 下载音质选择弹层：标准 / 较高 / 极高 / 无损 / Hi-Res / 超清母带（两列三行，适配 320×170）。
// 由 main.qml 统一弹出：歌单批量下载、单曲下载、已下载歌曲升级音质共用。
Rectangle {
    id: sheet
    anchors.fill: parent
    color: Theme.bgOverlay
    visible: false
    z: 100

    property string title: "选择下载音质"
    property string subtitle: ""
    property string currentLevel: "standard"
    property string fromLevel: ""
    property bool upgradeMode: false

    signal selected(string level)
    signal cancelled()

    readonly property var options: [
        { level: "standard", name: "标准", bitrate: "128k", desc: "省空间", icon: "music", tint: Theme.cSub },
        { level: "higher",   name: "较高", bitrate: "192k", desc: "均衡",   icon: "gauge", tint: Theme.cBlue },
        { level: "exhigh",   name: "极高", bitrate: "320k", desc: "高品质", icon: "star",  tint: Theme.cGold },
        { level: "lossless", name: "无损", bitrate: "FLAC", desc: "CD 级",  icon: "activity", tint: Theme.cGreen },
        { level: "hires",    name: "Hi-Res", bitrate: "24bit", desc: "超高清", icon: "flame", tint: Theme.cRedSoft },
        { level: "jyeffect", name: "超清母带", bitrate: "母带", desc: "臻品",   icon: "headphones", tint: Theme.cGold }
    ]

    function open(level) {
        currentLevel = Fmt.normalizeLevel(level)
        visible = true
    }

    function close() { visible = false }

    function canChoose(level) {
        if (!upgradeMode) return true
        return Fmt.levelRank(level) > Fmt.levelRank(fromLevel)
    }

    function choose(level) {
        if (!canChoose(level)) return
        currentLevel = Fmt.normalizeLevel(level)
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
        width: 292
        height: 154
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
            height: 28

            Rectangle { x: 12; y: 8; width: 3; height: 12; radius: 1.5; color: Theme.primary }
            Text {
                x: 20; y: 0; height: 28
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
                width: Math.max(0, Math.min(128, implicitWidth))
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

        // 音质选项（两列三行）
        Grid {
            anchors.top: header.bottom
            anchors.topMargin: 4
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            columns: 2
            columnSpacing: 6
            rowSpacing: 4

            Repeater {
                model: sheet.options
                Rectangle {
                    id: optRow
                    readonly property bool active: sheet.currentLevel === modelData.level
                    readonly property bool isCurrent: sheet.upgradeMode
                                                     && Fmt.normalizeLevel(sheet.fromLevel) === modelData.level
                    readonly property bool allowed: sheet.canChoose(modelData.level)
                    width: (parent.width - 6) / 2
                    height: 36
                    radius: 9
                    opacity: allowed ? 1.0 : 0.42
                    color: optMouse.pressed && allowed ? Theme.cSurface3
                                                       : (active ? Theme.cRedTint : Theme.bgTertiary)
                    border.width: 1
                    border.color: active ? Theme.cRedLine
                                         : (optMouse.pressed && allowed ? Theme.cBorderHi : Theme.border)

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: 7
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5
                        AppIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 12
                            name: modelData.icon
                            color: optRow.active ? Theme.cRedSoft : modelData.tint
                            filled: modelData.level === "exhigh"
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 0
                            Text {
                                text: modelData.name
                                color: optRow.active ? Theme.cRedSoft : Theme.cBright
                                font.pixelSize: Theme.fsSub
                                font.weight: Font.Medium
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                            Text {
                                text: modelData.desc
                                color: Theme.cOff
                                font.pixelSize: Theme.fsMini
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                        }
                    }

                    // 码率标签
                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        width: rateTxt.width + 8
                        height: 15
                        radius: 7
                        color: optRow.isCurrent ? Theme.withAlpha(Theme.cGreen, 0.16)
                               : (optRow.active ? Theme.withAlpha(Theme.primary, 0.22) : Theme.cSurface2)
                        Text {
                            id: rateTxt
                            anchors.centerIn: parent
                            text: optRow.isCurrent ? "当前" : modelData.bitrate
                            color: optRow.isCurrent ? Theme.cGreen
                                 : (optRow.active ? Theme.cRedSoft : Theme.cText)
                            font.pixelSize: Theme.fsMini
                            font.weight: Font.Medium
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                        }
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
