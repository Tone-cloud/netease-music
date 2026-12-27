import QtQuick 2.12
import "../components"

Rectangle {
    id: localPage
    objectName: "local"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.bgPrimary
    clip: true

    signal backClicked()
    signal playLocal(var file, var contextSongs)
    signal loaded(var item)

    property var files: []
    property var groups: []
    property var expanded: ({})
    property var rows: []
    property bool loading: false
    property bool offlineMode: false
    property var player: null
    property string selectedPath: ""

    Component.onCompleted: {
        localPage.loaded(localPage)
        localPage.refresh()
    }

    TopBar {
        id: topBar
        title: "本地音乐"
        subtitle: localPage.loading ? "扫描中..."
                  : (localPage.offlineMode ? "离线模式 · " + localPage.files.length + " 首"
                                           : "共 " + localPage.files.length + " 首")
        actionText: "↻"
        actionVisible: !localPage.loading
        onBackClicked: localPage.backClicked()
        onActionClicked: localPage.refresh()
    }

    // 离线提示条
    Rectangle {
        id: offlineBanner
        visible: localPage.offlineMode && localPage.files.length > 0
        x: 8
        y: 31
        width: parent.width - 16
        height: 18
        radius: 9
        color: Theme.withAlpha(Theme.warning, 0.16)
        border.color: Theme.withAlpha(Theme.warning, 0.35)
        border.width: 1
        Text {
            anchors.centerIn: parent
            text: "离线模式 · 仅显示本地已下载歌曲"
            color: Theme.warning
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
        }
    }

    // ── 空状态 ──
    Column {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 6
        spacing: 8
        visible: localPage.files.length === 0

        Rectangle {
            width: 44
            height: 44
            radius: 22
            color: Theme.bgCard
            border.color: Theme.border
            border.width: 1
            anchors.horizontalCenter: parent.horizontalCenter
            Text {
                anchors.centerIn: parent
                text: localPage.loading ? "…" : "♪"
                color: Theme.textTertiary
                font.pixelSize: Theme.fontLarge
                font.family: Theme.fontFamily
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: localPage.loading ? "正在扫描本地音乐..."
                  : (localPage.offlineMode ? "未找到本地歌曲" : "暂无本地音乐\n下载的歌曲会显示在这里")
            horizontalAlignment: Text.AlignHCenter
            color: Theme.textTertiary
            font.pixelSize: Theme.fontSmall
            font.family: Theme.fontFamily
        }
    }

    // ── 列表 ──
    ListView {
        id: fileList
        anchors.top: offlineBanner.visible ? offlineBanner.bottom : topBar.bottom
        anchors.topMargin: 4
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        clip: true
        cacheBuffer: 240
        visible: localPage.files.length > 0
        model: localPage.rows
        spacing: 4

        header: Item { width: 1; height: 2 }
        footer: Item { width: 1; height: 8 }

        delegate: Rectangle {
            id: rowItem
            x: 8
            width: fileList.width - 16
            height: modelData.isHeader === true ? 30 : 36
            radius: 10
            color: modelData.isHeader === true
                   ? Theme.bgSecondary
                   : (fileMouse.pressed ? Theme.bgCardHover : Theme.bgCard)
            border.color: modelData.isHeader === true ? Theme.borderLight : Theme.border
            border.width: 1

            // ── 歌单分组标题 ──
            Row {
                visible: modelData.isHeader === true
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 6

                Rectangle {
                    width: 16
                    height: 16
                    radius: 8
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.withAlpha(Theme.primary, 0.18)
                    Text {
                        anchors.centerIn: parent
                        text: modelData.expanded === true ? "▾" : "▸"
                        color: Theme.primaryLight
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.title || ""
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                    font.family: Theme.fontFamily
                    elide: Text.ElideRight
                    width: parent.width - 64
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (modelData.count || 0) + " 首"
                    color: Theme.textTertiary
                    font.pixelSize: Theme.fontTiny
                    font.family: Theme.fontFamily
                }
            }

            // ── 歌曲行 ──
            Row {
                visible: modelData.isHeader !== true
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 6
                spacing: 8

                Rectangle {
                    width: 26
                    height: 26
                    radius: 8
                    anchors.verticalCenter: parent.verticalCenter
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Theme.primary }
                        GradientStop { position: 1.0; color: Theme.primaryDark }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: "♪"
                        color: "white"
                        font.pixelSize: Theme.fontSmall
                        font.bold: true
                        font.family: Theme.fontFamily
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 26 - 8 - 28 - 6
                    spacing: 0

                    Text {
                        text: modelData.name || ""
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontSmall
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                        width: parent.width
                        maximumLineCount: 1
                    }
                    Row {
                        spacing: 4
                        Text {
                            text: (modelData.artist ? modelData.artist + " · " : "")
                                  + (modelData.sizeStr || "") + " " + (modelData.ext || "").toUpperCase()
                            color: Theme.textTertiary
                            font.pixelSize: Theme.fontTiny
                            font.family: Theme.fontFamily
                            elide: Text.ElideRight
                            width: Math.min(parent.parent.width - 22, implicitWidth)
                        }
                        Rectangle {
                            visible: modelData.lrc === true
                            width: 18
                            height: 13
                            radius: 4
                            color: Theme.redSoft
                            Text {
                                anchors.centerIn: parent
                                text: "词"
                                color: Theme.primaryLight
                                font.pixelSize: Theme.fontTiny
                                font.bold: true
                                font.family: Theme.fontFamily
                            }
                        }
                    }
                }

                // 删除
                Rectangle {
                    visible: !localPage.offlineMode
                    width: 26
                    height: 26
                    radius: 13
                    anchors.verticalCenter: parent.verticalCenter
                    color: delMouse.pressed ? Theme.withAlpha(Theme.error, 0.3) : "transparent"
                    border.color: Theme.withAlpha(Theme.error, 0.35)
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "×"
                        color: Theme.error
                        font.pixelSize: Theme.fontBody
                        font.bold: true
                        font.family: Theme.fontFamily
                    }
                    MouseArea {
                        id: delMouse
                        anchors.fill: parent
                        anchors.margins: -3
                        onClicked: {
                            localPage.selectedPath = modelData.path
                            deleteConfirm.visible = true
                        }
                    }
                }
            }

            MouseArea {
                id: fileMouse
                z: -1
                anchors.fill: parent
                onClicked: {
                    if (modelData.isHeader === true) localPage.toggleGroup(modelData.folder)
                    else localPage.playLocal(modelData, localPage.songsInFolder(modelData.folder))
                }
            }
        }
    }

    // ── 删除确认弹窗 ──
    Rectangle {
        id: deleteConfirm
        anchors.fill: parent
        color: Theme.bgOverlay
        visible: false
        z: 100

        Rectangle {
            width: 226
            height: 108
            radius: 16
            color: Theme.bgSecondary
            anchors.centerIn: parent
            border.color: Theme.borderLight
            border.width: 1
            z: 1

            Column {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                Text {
                    text: "删除本地歌曲"
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                    font.family: Theme.fontFamily
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    text: "将从设备中移除这首歌曲文件，无法恢复"
                    color: Theme.textTertiary
                    font.pixelSize: Theme.fontTiny
                    font.family: Theme.fontFamily
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 12

                    Rectangle {
                        width: 78
                        height: 28
                        radius: 14
                        color: cancelMouse.pressed ? Theme.bgCardHover : Theme.bgCard
                        border.color: Theme.borderLight
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: "取消"
                            color: Theme.textSecondary
                            font.pixelSize: Theme.fontSmall
                            font.family: Theme.fontFamily
                        }
                        MouseArea {
                            id: cancelMouse
                            anchors.fill: parent
                            anchors.margins: -2
                            onClicked: deleteConfirm.visible = false
                        }
                    }

                    Rectangle {
                        width: 78
                        height: 28
                        radius: 14
                        color: deleteMouse.pressed ? Theme.primaryDark : Theme.primary
                        Text {
                            anchors.centerIn: parent
                            text: "删除"
                            color: "white"
                            font.pixelSize: Theme.fontSmall
                            font.family: Theme.fontFamily
                            font.bold: true
                        }
                        MouseArea {
                            id: deleteMouse
                            anchors.fill: parent
                            anchors.margins: -2
                            onClicked: {
                                deleteConfirm.visible = false
                                localPage.deleteFile(localPage.selectedPath)
                            }
                        }
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: deleteConfirm.visible = false
        }
    }

    // ── 函数 ──
    function songsInFolder(folder) {
        var out = []
        var key = folder || ""
        for (var i = 0; i < localPage.groups.length; i++) {
            if (localPage.groups[i].key === key) {
                for (var j = 0; j < localPage.groups[i].songs.length; j++) {
                    out.push(localPage.groups[i].songs[j])
                }
                break
            }
        }
        return out
    }

    function refresh() {
        localPage.loading = true
        ApiClient.localList(function(d) {
            localPage.loading = false
            localPage.offlineMode = false
            if (d && d.code === 200 && d.files) {
                localPage.files = d.files
                localPage.groups = localPage.buildGroups(d.files)
                localPage.rows = localPage.buildRows()
            } else {
                console.log("[local] /local/list 返回异常，切换到插件扫描")
                localPage.loadFromPlugin()
            }
        }, function(e) {
            localPage.loading = false
            console.log("[local] 服务不可用，切换到插件扫描:", e)
            localPage.loadFromPlugin()
        })
    }

    function loadFromPlugin() {
        var hasPluginScan = localPage.player && typeof localPage.player.scanLocalMusic === "function"
        if (!hasPluginScan) {
            localPage.offlineMode = true
            localPage.files = []
            localPage.groups = []
            localPage.rows = []
            return
        }
        var files = []
        try {
            var raw = localPage.player.scanLocalMusic()
            var parsed = JSON.parse(raw)
            if (parsed && parsed.length > 0) files = parsed
        } catch (e2) {
            console.log("[local] 插件扫描结果解析失败:", e2)
        }
        localPage.offlineMode = true
        localPage.files = files
        localPage.groups = localPage.buildGroups(files)
        localPage.rows = localPage.buildRows()
    }

    function folderTitle(folder) {
        if (!folder || folder.length === 0) return "本地音乐"
        var parts = String(folder).split("/")
        var last = parts[parts.length - 1]
        if (last === "netease") return "单曲 / 未分类"
        return last
    }

    function buildGroups(files) {
        var groups = ({})
        var order = []
        for (var i = 0; i < files.length; i++) {
            var f = files[i]
            var key = f.folder || ""
            if (!groups[key]) {
                groups[key] = []
                order.push(key)
            }
            groups[key].push(f)
        }
        order.sort(function(a, b) {
            var ra = (a === "" || a === "netease") ? 0 : 1
            var rb = (b === "" || b === "netease") ? 0 : 1
            if (ra !== rb) return ra - rb
            return String(a).localeCompare(String(b))
        })
        var rows = []
        for (var g = 0; g < order.length; g++) {
            var key2 = order[g]
            var arr = groups[key2]
            arr.sort(function(a, b) {
                var ka = (a.index && a.index > 0) ? a.index : (1000000 + (a.modTime || 0))
                var kb = (b.index && b.index > 0) ? b.index : (1000000 + (b.modTime || 0))
                if (ka !== kb) return ka - kb
                return String(a.name).localeCompare(String(b.name))
            })
            rows.push({ key: key2, title: localPage.folderTitle(key2), songs: arr, count: arr.length })
        }
        return rows
    }

    function buildRows() {
        var rows = []
        for (var g = 0; g < localPage.groups.length; g++) {
            var grp = localPage.groups[g]
            var open = localPage.expanded[grp.key] === true
            rows.push({ isHeader: true, title: grp.title, count: grp.count,
                        folder: grp.key, expanded: open })
            if (!open) continue
            for (var j = 0; j < grp.songs.length; j++) {
                var item = grp.songs[j]
                item.isHeader = false
                rows.push(item)
            }
        }
        return rows
    }

    function toggleGroup(key) {
        var next = ({})
        for (var k in localPage.expanded) next[k] = localPage.expanded[k]
        next[key] = !(localPage.expanded[key] === true)
        localPage.expanded = next
        localPage.rows = localPage.buildRows()
    }

    function deleteFile(path) {
        ApiClient.localDelete(path, function(d) {
            if (d && d.code === 200) {
                console.log("[local] 已删除:", path)
                localPage.refresh()
            }
        }, function(e) {
            console.log("[local] 删除失败:", e)
        })
    }
}
