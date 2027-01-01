import QtQuick 2.12
import "../components"
import "../components/Format.js" as Fmt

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
    signal toastMessage(string msg)

    property var files: []
    property string currentDir: ""          // 相对 /userdisk/Music 的目录路径，"" 为根目录
    property var rows: []
    property bool loading: false
    property bool offlineMode: false
    property var player: null
    property string selectedPath: ""
    property string selectedName: ""
    property bool selecting: false          // 多选模式
    property var selectedList: []
    property var pendingPaths: []           // 待删除路径列表（确认弹窗用）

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
        if (localPage.selecting) {
            localPage.exitSelection()
            return
        }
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
                localPage.pruneSelection()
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

    // ── 多选批量管理 ──
    function hasAudioInDir() {
        for (var i = 0; i < localPage.rows.length; ++i) {
            if (localPage.rows[i].isFolder !== true) return true
        }
        return false
    }

    function startSelection() {
        if (localPage.offlineMode || !localPage.hasAudioInDir()) {
            localPage.toastMessage(localPage.offlineMode ? "离线模式不支持删除" : "当前目录没有歌曲")
            return
        }
        localPage.selecting = true
        localPage.selectedList = []
    }

    function exitSelection() {
        localPage.selecting = false
        localPage.selectedList = []
    }

    function isSelected(path) {
        var list = localPage.selectedList
        for (var i = 0; i < list.length; ++i) {
            if (list[i] === path) return true
        }
        return false
    }

    function toggleSelected(path) {
        var list = localPage.selectedList.slice(0)
        for (var i = 0; i < list.length; ++i) {
            if (list[i] === path) {
                list.splice(i, 1)
                localPage.selectedList = list
                return
            }
        }
        list.push(path)
        localPage.selectedList = list
    }

    function allAudioSelected() {
        var audio = localPage.songsInCurrentDir()
        if (audio.length === 0) return false
        for (var i = 0; i < audio.length; ++i) {
            if (!localPage.isSelected(audio[i].path)) return false
        }
        return true
    }

    function toggleSelectAll() {
        if (localPage.allAudioSelected()) {
            localPage.selectedList = []
            return
        }
        var audio = localPage.songsInCurrentDir()
        var out = []
        for (var i = 0; i < audio.length; ++i) out.push(audio[i].path)
        localPage.selectedList = out
    }

    function pruneSelection() {
        if (localPage.selectedList.length === 0) return
        var valid = {}
        for (var i = 0; i < localPage.files.length; ++i) valid[localPage.files[i].path] = true
        var out = []
        for (var j = 0; j < localPage.selectedList.length; ++j) {
            if (valid[localPage.selectedList[j]]) out.push(localPage.selectedList[j])
        }
        localPage.selectedList = out
        if (!localPage.hasAudioInDir()) localPage.exitSelection()
    }

    function askDelete(paths) {
        if (!paths || paths.length === 0) return
        localPage.pendingPaths = paths.slice(0)
        localPage.selectedName = ""
        if (paths.length === 1) {
            for (var i = 0; i < localPage.rows.length; ++i) {
                if (localPage.rows[i].path === paths[0]) {
                    localPage.selectedName = localPage.rows[i].name || ""
                    break
                }
            }
        }
        deleteConfirm.visible = true
    }

    function deleteFiles(paths) {
        if (!paths || paths.length === 0) return
        ApiClient.localDeleteMany(paths, function(d) {
            if (d && d.code === 200) {
                var okCount = d.deleted || 0
                var failCount = d.failed || 0
                localPage.toastMessage("已删除 " + okCount + " 首" + (failCount > 0 ? "，失败 " + failCount : ""))
                localPage.exitSelection()
                localPage.refresh()
            } else {
                localPage.toastMessage((d && d.msg) || "删除失败")
            }
        }, function(e) {
            localPage.toastMessage("删除失败：" + e)
        })
    }

    function deleteFile(path) {
        localPage.deleteFiles([path])
    }

    // ── 顶部栏 ──
    TopBar {
        id: topBar
        title: localPage.currentTitle()
        subtitle: localPage.subtitleText()
        actionIcon: localPage.selecting ? "" : "refresh"
        actionText: localPage.selecting ? "完成" : ""
        actionAccent: localPage.selecting
        actionVisible: localPage.selecting || (!localPage.loading && localPage.hasAudioInDir())
        secondaryText: localPage.selecting ? "" : "选择"
        secondaryVisible: !localPage.selecting && !localPage.offlineMode && localPage.hasAudioInDir()
        onBackClicked: localPage.handleBack()
        onActionClicked: {
            if (localPage.selecting) localPage.exitSelection()
            else localPage.refresh()
        }
        onSecondaryClicked: localPage.startSelection()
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

    // ── 多选底部操作栏 ──
    Rectangle {
        id: selectBar
        visible: localPage.selecting
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 34
        color: "#141824"
        border.width: 0
        Rectangle { width: parent.width; height: 1; color: Theme.cBorder; anchors.top: parent.top }

        Text {
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            text: localPage.selectedList.length > 0
                  ? ("已选 " + localPage.selectedList.length + " 首")
                  : "请选择要删除的歌曲"
            color: localPage.selectedList.length > 0 ? Theme.cBright : Theme.cOff
            font.pixelSize: Theme.fsSub
            font.weight: Font.Medium
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Rectangle {
                width: 56; height: 24; radius: 12
                color: allMouse.pressed ? Theme.border : Theme.bgSecondary
                border.width: 1; border.color: Theme.border
                Text {
                    anchors.centerIn: parent
                    text: localPage.allAudioSelected() ? "取消全选" : "全选"
                    color: Theme.cText
                    font.pixelSize: Theme.fsCap
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                MouseArea {
                    id: allMouse
                    anchors.fill: parent
                    anchors.margins: -3
                    onClicked: localPage.toggleSelectAll()
                }
            }

            Rectangle {
                width: 60; height: 24; radius: 12
                opacity: localPage.selectedList.length > 0 ? 1.0 : 0.4
                color: delMouse.pressed ? Theme.primaryDark : Theme.cRed
                Row {
                    anchors.centerIn: parent
                    spacing: 3
                    AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 10; name: "trash-2"; color: "#FFFFFF" }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: localPage.selectedList.length > 0 ? ("删除(" + localPage.selectedList.length + ")") : "删除"
                        color: "#FFFFFF"
                        font.pixelSize: Theme.fsCap
                        font.weight: Font.Medium
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                }
                MouseArea {
                    id: delMouse
                    anchors.fill: parent
                    anchors.margins: -3
                    enabled: localPage.selectedList.length > 0
                    onClicked: localPage.askDelete(localPage.selectedList)
                }
            }
        }
    }

    // ── 目录 / 文件列表 ──
    ListView {
        id: fileList
        anchors.top: topBar.bottom
        anchors.topMargin: 2
        anchors.bottom: localPage.selecting ? selectBar.top : parent.bottom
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
            readonly property bool isAudio: modelData.isFolder !== true
            readonly property bool checked: isAudio && localPage.selecting && localPage.isSelected(modelData.path)
            color: checked ? Theme.cRedTint : (rowMouse.pressed ? Theme.cSurface2 : "#141824")
            border.color: checked ? Theme.cRedLine : Theme.cBorder
            border.width: 1

            // 文件夹行
            Item {
                visible: modelData.isFolder === true
                anchors.fill: parent
                opacity: localPage.selecting ? 0.4 : 1.0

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

                // 多选勾选圈
                Rectangle {
                    visible: localPage.selecting
                    x: 6; y: 13
                    width: 18; height: 18; radius: 9
                    color: rowItem.checked ? Theme.cRed : "transparent"
                    border.width: 1.5
                    border.color: rowItem.checked ? Theme.cRed : Theme.cBorderHi
                    AppIcon {
                        visible: rowItem.checked
                        anchors.centerIn: parent
                        size: 10
                        name: "check"
                        color: "#FFFFFF"
                    }
                }

                Rectangle {
                    x: localPage.selecting ? 28 : 10; y: 8
                    width: 28; height: 28; radius: 8
                    color: Theme.cRedTint
                    border.width: 1; border.color: Theme.cRedLine
                    AppIcon {
                        anchors.centerIn: parent
                        size: 15; name: "music"; color: Theme.cRedSoft
                    }
                }
                Text {
                    x: localPage.selecting ? 62 : 48; y: 6
                    width: parent.width - x - 42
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
                    x: localPage.selecting ? 62 : 48; y: 23
                    width: parent.width - x - 42
                    text: {
                        var ext = localPage.extLabel(modelData)
                        var lv = Fmt.levelShort(modelData.level)
                        return (modelData.artist ? modelData.artist + " · " : "")
                               + (modelData.sizeStr || "") + " · " + ext
                               + (lv !== "" && lv !== ext ? " · " + lv : "")
                               + (modelData.lrc === true ? " · 歌词" : "")
                    }
                    color: Theme.cOff
                    font.pixelSize: Theme.fsCap
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                Rectangle {
                    visible: !localPage.offlineMode && !localPage.selecting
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
                        if (!localPage.selecting) localPage.enterFolder(modelData.path)
                    } else if (localPage.selecting) {
                        localPage.toggleSelected(modelData.path)
                    } else {
                        localPage.playLocal(modelData, localPage.songsInCurrentDir())
                    }
                }
            }
            // 删除按钮的点击区域置于整行之上
            MouseArea {
                visible: modelData.isFolder !== true && !localPage.offlineMode && !localPage.selecting
                anchors.right: parent.right
                anchors.rightMargin: 2
                anchors.verticalCenter: parent.verticalCenter
                width: 38; height: 40
                onClicked: {
                    localPage.selectedName = modelData.name || ""
                    localPage.askDelete([modelData.path])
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
                    text: localPage.pendingPaths.length > 1
                          ? ("删除 " + localPage.pendingPaths.length + " 首歌曲")
                          : "删除本地歌曲"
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
                    text: localPage.pendingPaths.length > 1
                          ? "将从设备中移除 " + localPage.pendingPaths.length + " 首歌曲及其歌词，无法恢复"
                          : (localPage.selectedName !== ""
                             ? "将从设备中移除「" + localPage.selectedName + "」"
                             : "将从设备中移除此歌曲文件，无法恢复")
                    color: Theme.cSub
                    font.pixelSize: Theme.fsSub
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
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
                                localPage.deleteFiles(localPage.pendingPaths)
                            }
                        }
                    }
                }
            }
        }
    }
}
