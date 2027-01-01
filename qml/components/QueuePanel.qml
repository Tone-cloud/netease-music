import QtQuick 2.12
import "."
import "Format.js" as Fmt

// 全局播放队列弹层（Bili 风格卡片）：点击背景或关闭钮关闭；
// 队列行显示序号 / 播放中指示 / 歌曲名 / 已下载或「未下载」下载按钮（复用 Icons.js 图标）。
Rectangle {
    id: panel
    anchors.fill: parent
    color: Theme.bgOverlay
    visible: false
    z: 90

    property var playlist: []
    property int currentIndex: -1
    property var downloadedIds: []
    property var downloadedLevels: ({})
    property var pathResolver: null

    signal closeClicked()
    signal indexClicked(int index)
    signal downloadClicked(var song)

    function open() { visible = true }

    // 打开时把当前播放歌曲滚到可见位置
    onVisibleChanged: {
        if (visible && panel.currentIndex >= 0)
            Qt.callLater(function() {
                if (list.count > 0)
                    list.positionViewAtIndex(Math.min(panel.currentIndex, list.count - 1), ListView.Beginning)
            })
    }

    function isDownloaded(song) {
        if (!song) return false
        if (song.isLocal === true) return true
        if (song.downloaded === true) return true
        if (song.localPath && song.localPath !== "") return true
        if (panel.pathResolver) {
            var p = panel.pathResolver(song)
            if (p && p !== "") return true
        }
        var id = String(song.id !== undefined && song.id !== null ? song.id : "")
        if (id !== "" && panel.downloadedIds) {
            for (var i = 0; i < panel.downloadedIds.length; ++i) {
                if (String(panel.downloadedIds[i]) === id) return true
            }
        }
        return false
    }

    function songLevel(song) {
        if (!song) return ""
        if (song.level && song.level !== "") return song.level
        var id = String(song.id !== undefined && song.id !== null ? song.id : "")
        if (id !== "" && panel.downloadedLevels && panel.downloadedLevels[id])
            return panel.downloadedLevels[id]
        return ""
    }

    MouseArea {
        anchors.fill: parent
        onClicked: panel.closeClicked()
    }

    Rectangle {
        width: 292
        height: 148
        radius: 14
        anchors.centerIn: parent
        color: Theme.bgSecondary
        border.color: Theme.border
        border.width: 1

        MouseArea { anchors.fill: parent }

        // ── 头部 ──
        Item {
            id: header
            width: parent.width
            height: 30

            Rectangle {
                x: 12; y: 9; width: 3; height: 12; radius: 1.5
                color: Theme.primary
            }
            Row {
                x: 20; y: 0; height: 30
                spacing: 5
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "播放队列"
                    color: Theme.cBright
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: panel.playlist.length + " 首"
                    color: Theme.cOff
                    font.pixelSize: Theme.fsCap
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }
            Rectangle {
                x: 0; y: parent.height - 1
                width: parent.width; height: 1
                color: Theme.withAlpha(Theme.cBorder, 0.7)
            }
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: 22; height: 22; radius: 11
                color: closeMouse.pressed ? Theme.cSurface3 : Theme.bgTertiary
                border.color: closeMouse.pressed ? Theme.primary : Theme.border
                border.width: 1
                AppIcon { anchors.centerIn: parent; size: 11; name: "x"; color: Theme.cSub }
                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    anchors.margins: -4
                    onClicked: panel.closeClicked()
                }
            }
        }

        // ── 队列列表 ──
        ListView {
            id: list
            anchors.top: header.bottom
            anchors.topMargin: 4
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            anchors.bottomMargin: 6
            clip: true
            // 弹层关闭时不构建队列行，避免歌单变化时在后台反复重建 delegate
            model: panel.visible ? panel.playlist : []
            spacing: 2
            cacheBuffer: 120
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
                id: row
                width: list.width
                height: 30
                radius: 8
                readonly property bool isCurrent: index === panel.currentIndex
                readonly property bool downloaded: panel.isDownloaded(modelData)
                readonly property string levelShort: Fmt.levelShort(panel.songLevel(modelData))
                readonly property bool hasLevel: downloaded && levelShort !== ""
                color: isCurrent ? Theme.cRedTint
                       : (rowMouse.pressed ? Theme.cSurface2 : "transparent")
                border.width: isCurrent ? 1 : 0
                border.color: Theme.cRedLine

                // 左侧：播放中均衡器 / 序号
                Item {
                    x: 4; y: 0
                    width: 20; height: 30

                    Row {
                        visible: row.isCurrent
                        anchors.centerIn: parent
                        spacing: 2
                        Rectangle { width: 2; height: 6; radius: 1; color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                        Rectangle { width: 2; height: 12; radius: 1; color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                        Rectangle { width: 2; height: 9; radius: 1; color: Theme.primary; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Text {
                        visible: !row.isCurrent
                        anchors.centerIn: parent
                        text: index + 1
                        color: Theme.cOff
                        font.pixelSize: Theme.fsCap
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                }

                // 歌曲名
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 27
                    anchors.right: parent.right
                    anchors.rightMargin: row.hasLevel ? 44 : (row.downloaded ? 26 : 64)
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.name || "未知歌曲"
                    color: row.isCurrent ? Theme.cRedSoft : Theme.cBright
                    font.pixelSize: Theme.fsSub
                    font.weight: row.isCurrent ? Font.Medium : Font.Normal
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }

                // 已下载：显示音质短标（未知音质时退回绿色勾标）
                Rectangle {
                    visible: row.hasLevel
                    anchors.right: parent.right
                    anchors.rightMargin: 5
                    anchors.verticalCenter: parent.verticalCenter
                    width: lvlText.implicitWidth + 10
                    height: 16
                    radius: 8
                    color: Theme.withAlpha(Theme.cGreen, 0.14)
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.cGreen, 0.36)
                    Text {
                        id: lvlText
                        anchors.centerIn: parent
                        text: row.levelShort
                        color: Theme.cGreen
                        font.pixelSize: 8
                        font.weight: Font.Medium
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                }

                // 已下载（无音质信息）：绿色勾标
                AppIcon {
                    visible: row.downloaded && !row.hasLevel
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    size: 12
                    name: "download-check"
                    color: Theme.cGreen
                }

                // 未下载：重做的下载按钮（图标 + 文字胶囊）
                Rectangle {
                    visible: !row.downloaded
                    anchors.right: parent.right
                    anchors.rightMargin: 5
                    anchors.verticalCenter: parent.verticalCenter
                    width: 54; height: 20; radius: 10
                    color: dlMouse.pressed ? Theme.withAlpha(Theme.primary, 0.28) : Theme.bgTertiary
                    border.width: 1
                    border.color: dlMouse.pressed ? Theme.primary : Theme.cBorderHi
                    scale: dlMouse.pressed ? 0.94 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    Row {
                        anchors.centerIn: parent
                        spacing: 3
                        AppIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 10
                            name: "download"
                            color: Theme.cRedSoft
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "未下载"
                            color: Theme.cRedSoft
                            font.pixelSize: Theme.fsMini
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                        }
                    }
                    MouseArea {
                        id: dlMouse
                        anchors.fill: parent
                        anchors.margins: -4
                        onClicked: panel.downloadClicked(modelData)
                    }
                }

                // 行点击（避开右侧下载按钮）
                MouseArea {
                    id: rowMouse
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    anchors.rightMargin: row.hasLevel ? 44 : (row.downloaded ? 26 : 64)
                    onClicked: panel.indexClicked(index)
                }
            }
        }

        // ── 空队列 ──
        Column {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 6
            spacing: 5
            visible: panel.playlist.length === 0
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 36; height: 36; radius: 18
                color: Theme.bgTertiary
                border.width: 1; border.color: Theme.border
                AppIcon { anchors.centerIn: parent; size: 17; name: "inbox"; color: Theme.cOff }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "播放队列还是空的"
                color: Theme.cSub
                font.pixelSize: Theme.fsSub
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "去歌单或搜索里挑一首吧"
                color: Theme.cOff
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
        }
    }
}
