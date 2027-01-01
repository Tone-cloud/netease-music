import QtQuick 2.12
import "../components"

// 本地音乐：文件管理器式目录浏览。
// 根目录列出文件夹；点击文件夹进入，查看子文件夹与该目录下的音频文件，返回键逐级返回上级。
Rectangle {
    id: localPage
    objectName: "local"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.cBg
    clip: true

    signal backClicked()
    signal playLocal(var file, var contextSongs)
    signal loaded(var item)

    property var files: []
    property string currentDir: ""          // 相对 /userdisk/Music 的目录路径，"" 为根目录
    property var rows: []
    property bool loading: false
    property bool offlineMode: false
    property var player: null
    property string selectedPath: ""
    property string selectedName: ""

    Component.onCompleted: {
        localPage.loaded(localPage)
        localPage.refresh()
    }

    // ── 目录路径工具 ──
    function normFolder(f) {
        var s = String(f || "")
        while (s.length > 0 && s.charAt(0) === "/") s = s.substring(1)
        while (s.length > 0 && s.charAt(s.length - 1) === "/") s = s.substring(0, s.length - 1)
        return s
    }

    function folderLabel(seg) {
        return seg === "netease" ? "网易云音乐" : seg
    }

    function currentTitle() {
        if (localPage.currentDir === "") return "本地音乐"
        var parts = localPage.currentDir.split("/")
        return folderLabel(parts[parts.length - 1])
    }

    function pathLabel() {
        if (localPage.currentDir === "") return ""
        var parts = localPage.currentDir.split("/")
        var out = []
        for (var i = 0; i < parts.length; ++i) out.push(folderLabel(parts[i]))
        return "本地音乐 / " + out.join(" / ")
    }

    function parentDir(path) {
        var idx = String(path || "").lastIndexOf("/")
        return idx < 0 ? "" : String(path).substring(0, idx)
    }

    function dirExists(path) {
        if (path === "") return true
        for (var i = 0; i < localPage.files.length; ++i) {
            var f = normFolder(localPage.files[i].folder)
            if (f === path || f.indexOf(path + "/") === 0) return true
        }
        return false
    }

    function subtitleText() {
        if (localPage.loading) return "正在扫描本地音乐…"
        var dirs = 0
        var songs = 0
        for (var i = 0; i < localPage.rows.length; ++i) {
            if (localPage.rows[i].isFolder === true) dirs += 1
            else songs += 1
        }
        var parts = []
        if (localPage.currentDir !== "") parts.push(localPage.pathLabel())
        if (dirs > 0) parts.push(dirs + " 个文件夹")
        parts.push(songs + " 首歌曲")
        if (localPage.offlineMode) parts.push("离线")
        return parts.join(" · ")
    }

    function songsInCurrentDir() {
        var out = []
        for (var i = 0; i < localPage.rows.length; ++i) {
            if (localPage.rows[i].isFolder !== true) out.push(localPage.rows[i])
        }
        return out
    }

    function sortSongs(a, b) {
        var ka = (a.index && a.index > 0) ? a.index : (1000000 + (a.modTime || 0))
        var kb = (b.index && b.index > 0) ? b.index : (1000000 + (b.modTime || 0))
        if (ka !== kb) return ka - kb
        return String(a.name || "").localeCompare(String(b.name || ""))
    }

    // 根据当前目录生成：子文件夹（在前）+ 当前目录下的音频文件（在后）
    function buildRows() {
        var dir = localPage.currentDir
        var folderMap = {}
        var folderPaths = []
        var songs = []

        for (var i = 0; i < localPage.files.length; ++i) {
            var file = localPage.files[i]
            var folder = localPage.normFolder(file.folder)
            if (folder === dir) {
                songs.push(file)
                continue
            }
            var child = ""
            var childPath = ""
            if (dir === "") {
                var first = folder.split("/")[0]
                if (first) {
                    child = first
                    childPath = first
                }
            } else if (folder.indexOf(dir + "/") === 0) {
                var rest = folder.substring(dir.length + 1)
                child = rest.split("/")[0]
                if (child) childPath = dir + "/" + child
            }
            if (child !== "" && !folderMap[childPath]) {
                folderMap[childPath] = true
                folderPaths.push(childPath)
            }
        }

        // 统计每个子文件夹下的歌曲总数
        var counts = {}
        for (var p = 0; p < folderPaths.length; ++p) counts[folderPaths[p]] = 0
        for (var j = 0; j < localPage.files.length; ++j) {
            var f = localPage.normFolder(localPage.files[j].folder)
            for (var q = 0; q < folderPaths.length; ++q) {
                var fp = folderPaths[q]
                if (f === fp || f.indexOf(fp + "/") === 0) counts[fp] += 1
            }
        }

        folderPaths.sort(function(a, b) {
            var la = localPage.folderLabel(a.substring(a.lastIndexOf("/") + 1))
            var lb = localPage.folderLabel(b.substring(b.lastIndexOf("/") + 1))
            if (la === "网易云音乐" && lb !== "网易云音乐") return -1
            if (lb === "网易云音乐" && la !== "网易云音乐") return 1
            return la.localeCompare(lb)
        })

        var out = []
        for (var k = 0; k < folderPaths.length; ++k) {
            var path = folderPaths[k]
            var label = localPage.folderLabel(path.substring(path.lastIndexOf("/") + 1))
            // 该文件夹下直接包含的子文件夹数量
            var subs = 0
            for (var s = 0; s < folderPaths.length; ++s) {
                if (folderPaths[s].indexOf(path + "/") === 0
                        && folderPaths[s].substring(path.length + 1).indexOf("/") < 0) subs += 1
            }
            out.push({
                isFolder: true, path: path, name: label,
                songCount: counts[path] || 0, subCount: subs
            })
        }
        songs.sort(localPage.sortSongs)
        for (var m = 0; m < songs.length; ++m) {
            var item = songs[m]
            item.isFolder = false
            out.push(item)
        }
        localPage.rows = out
    }

    function enterFolder(path) {
        localPage.currentDir = path
        localPage.buildRows()
    }

    function handleBack() {
        if (localPage.currentDir !== "") {
            localPage.enterFolder(localPage.parentDir(localPage.currentDir))
        } else {
            localPage.backClicked()
        }
    }

    function extLabel(file) {
        var e = String(file.ext || "").replace(".", "").toUpperCase()
        return e.length > 0 ? e : "AUDIO"
    }

    function refresh() {
        localPage.loading = true
        ApiClient.localList(function(d) {
            localPage.loading = false
            localPage.offlineMode = false
            if (d && d.code === 200 && d.files) {
                localPage.files = d.files
                if (!localPage.dirExists(localPage.currentDir)) localPage.currentDir = ""
                localPage.buildRows()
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
            localPage.currentDir = ""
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
        if (!localPage.dirExists(localPage.currentDir)) localPage.currentDir = ""
        localPage.buildRows()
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

    // ── 顶部栏 ──
    TopBar {
        id: topBar
        title: localPage.currentTitle()
        subtitle: localPage.subtitleText()
        actionIcon: "refresh"
        actionVisible: !localPage.loading
        onBackClicked: localPage.handleBack()
        onActionClicked: localPage.refresh()
    }

    // ── 空状态 ──
    Column {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 10
        spacing: 8
        visible: localPage.rows.length === 0

        Rectangle {
            width: 42; height: 42; radius: 21
            color: Theme.cSurface
            border.color: Theme.cBorder
            border.width: 1
            anchors.horizontalCenter: parent.horizontalCenter
            AppIcon {
                anchors.centerIn: parent
                size: 18
                name: localPage.currentDir === "" ? "folder" : "music"
                color: Theme.cOff
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: localPage.loading ? "正在扫描本地音乐…"
                  : (localPage.currentDir !== "" ? "此文件夹为空"
                     : (localPage.offlineMode ? "未找到本地歌曲" : "暂无本地音乐，下载的歌曲会显示在这里"))
            color: Theme.cSub
            font.pixelSize: Theme.fsBody
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
    }

    // ── 目录 / 文件列表 ──
    ListView {
        id: fileList
        anchors.top: topBar.bottom
        anchors.topMargin: 2
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        clip: true
        cacheBuffer: 240
        visible: localPage.rows.length > 0
        model: localPage.rows
        spacing: 3
        boundsBehavior: Flickable.StopAtBounds

        header: Item { width: 1; height: 2 }
        footer: Item { width: 1; height: 6 }

        delegate: Rectangle {
            id: rowItem
            x: 8
            width: fileList.width - 16
            height: 44
            radius: 10
            color: rowMouse.pressed ? Theme.cSurface2 : "#141824"
            border.color: Theme.cBorder
            border.width: 1

            // 文件夹行
            Item {
                visible: modelData.isFolder === true
                anchors.fill: parent

                Rectangle {
                    x: 10; y: 8
                    width: 28; height: 28; radius: 8
                    color: Theme.cGoldBg
                    border.width: 1; border.color: Theme.cGoldLine
                    AppIcon {
                        anchors.centerIn: parent
                        size: 15; name: "folder"; color: Theme.cGold
                    }
                }
                Text {
                    x: 48; y: 6
                    width: parent.width - 48 - 28
                    text: modelData.name || ""
                    color: Theme.cBright
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                Text {
                    x: 48; y: 23
                    width: parent.width - 48 - 28
                    text: (modelData.songCount || 0) + " 首歌曲"
                          + ((modelData.subCount || 0) > 0 ? " · " + modelData.subCount + " 个子文件夹" : "")
                    color: Theme.cOff
                    font.pixelSize: Theme.fsCap
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    size: 12; name: "chevron-right"; color: Theme.cOff
                }
            }

            // 音频文件行
            Item {
                visible: modelData.isFolder !== true
                anchors.fill: parent

                Rectangle {
                    x: 10; y: 8
                    width: 28; height: 28; radius: 8
                    color: Theme.cRedTint
                    border.width: 1; border.color: Theme.cRedLine
                    AppIcon {
                        anchors.centerIn: parent
                        size: 15; name: "music"; color: Theme.cRedSoft
                    }
                }
                Text {
                    x: 48; y: 6
                    width: parent.width - 48 - 42
                    text: modelData.name || ""
                    color: Theme.cText
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                Text {
                    x: 48; y: 23
                    width: parent.width - 48 - 42
                    text: (modelData.artist ? modelData.artist + " · " : "")
                          + (modelData.sizeStr || "") + " · " + localPage.extLabel(modelData)
                          + (modelData.lrc === true ? " · 歌词" : "")
                    color: Theme.cOff
                    font.pixelSize: Theme.fsCap
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                Rectangle {
                    visible: !localPage.offlineMode
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 26; height: 26; radius: 13
                    color: Theme.withAlpha(Theme.error, 0.16)
                    border.color: Theme.withAlpha(Theme.error, 0.45)
                    border.width: 1
                    AppIcon {
                        anchors.centerIn: parent
                        size: 12; name: "x"; color: Theme.error
                    }
                }
            }

            MouseArea {
                id: rowMouse
                anchors.fill: parent
                // 删除按钮位于上层，需避免整行点击误触发
                onClicked: {
                    if (modelData.isFolder === true) {
                        localPage.enterFolder(modelData.path)
                    } else {
                        localPage.playLocal(modelData, localPage.songsInCurrentDir())
                    }
                }
            }
            // 删除按钮的点击区域置于整行之上
            MouseArea {
                visible: modelData.isFolder !== true && !localPage.offlineMode
                anchors.right: parent.right
                anchors.rightMargin: 2
                anchors.verticalCenter: parent.verticalCenter
                width: 38; height: 40
                onClicked: {
                    localPage.selectedPath = modelData.path
                    localPage.selectedName = modelData.name || ""
                    deleteConfirm.visible = true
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

        MouseArea {
            anchors.fill: parent
            onClicked: deleteConfirm.visible = false
        }

        Rectangle {
            width: 232
            height: 118
            radius: 16
            color: Theme.cSurface
            anchors.centerIn: parent
            border.color: Theme.cBorderHi
            border.width: 1

            MouseArea { anchors.fill: parent }

            Column {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                anchors.topMargin: 14
                spacing: 7

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "删除本地歌曲"
                    color: Theme.cBright
                    font.pixelSize: Theme.fsHead
                    font.weight: Font.DemiBold
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: localPage.selectedName !== ""
                          ? "将从设备中移除「" + localPage.selectedName + "」"
                          : "将从设备中移除此歌曲文件，无法恢复"
                    color: Theme.cSub
                    font.pixelSize: Theme.fsSub
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 12

                    Rectangle {
                        width: 84; height: 30; radius: 15
                        color: cancelMouse.pressed ? Theme.cSurface2 : Theme.cSurface2
                        border.color: Theme.cBorderHi
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: "取消"
                            color: Theme.cText
                            font.pixelSize: Theme.fsBody
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                        }
                        MouseArea {
                            id: cancelMouse
                            anchors.fill: parent
                            onClicked: deleteConfirm.visible = false
                        }
                    }

                    Rectangle {
                        width: 84; height: 30; radius: 15
                        color: deleteMouse.pressed ? Theme.primaryDark : Theme.cRed
                        Text {
                            anchors.centerIn: parent
                            text: "删除"
                            color: "#FFFFFF"
                            font.pixelSize: Theme.fsBody
                            font.weight: Font.Medium
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                        }
                        MouseArea {
                            id: deleteMouse
                            anchors.fill: parent
                            onClicked: {
                                deleteConfirm.visible = false
                                localPage.deleteFile(localPage.selectedPath)
                            }
                        }
                    }
                }
            }
        }
    }
}
