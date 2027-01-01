import QtQuick 2.12
import "../components"
import "../components/Format.js" as Fmt

// 歌单详情：合并后的单行头部（返回 + 封面 + 标题 + 播放/下载）+ B 站风格下载进度 + 歌曲列表
Rectangle {
    id: playlistPage
    objectName: "playlist"
    width: 320
    height: 170
    color: Theme.cBg
    clip: true

    signal backClicked()
    signal playSong(var song, var contextSongs)
    signal playAll(var songs)
    signal loaded(var item)
    signal toastMessage(string msg)
    signal batchFinished()

    property string playlistId: ""
    property string playlistName: "歌单"
    property string coverImgUrl: ""
    property int playCount: 0
    property var songs: []
    property bool loading: false

    // 当前播放 / 已下载（由 main.qml 注入）
    property string currentSongId: ""
    property bool playing: false
    property var downloadedIds: []
    property int downloadTick: 0

    // 批量下载状态
    property bool batchDownloading: false
    property bool batchJustDone: false
    property int batchTotal: 0
    property int batchDone: 0
    property int batchFailed: 0
    property string batchCurrentName: ""
    property real batchCurrentProgress: 0

    readonly property real batchOverall: {
        if (batchTotal <= 0) return 0
        if (!batchDownloading) return 1
        return Math.max(0, Math.min(1, (batchDone + batchCurrentProgress) / batchTotal))
    }
    readonly property string batchTitle: {
        if (batchDownloading)
            return "正在下载 " + Math.min(batchDone + 1, batchTotal) + "/" + batchTotal
        if (batchFailed >= batchTotal && batchTotal > 0)
            return "下载失败"
        return "下载完成 · " + batchDone + " 首" + (batchFailed > 0 ? "，失败 " + batchFailed : "")
    }
    readonly property string batchDetail: {
        if (batchDownloading) return batchCurrentName !== "" ? batchCurrentName : "准备中…"
        return batchFailed >= batchTotal && batchTotal > 0 ? "请检查网络后重试" : ("歌单「" + playlistName + "」")
    }
    readonly property string batchState: {
        if (batchDownloading) return "running"
        return (batchFailed >= batchTotal && batchTotal > 0) ? "error" : "done"
    }

    Component.onCompleted: playlistPage.loaded(playlistPage)

    function formatCount(n) { return Fmt.count(n) }

    function isCurrentSong(song) {
        var tick = playlistPage.downloadTick // 仅用于让依赖项保持响应
        return tick >= 0 && playlistPage.currentSongId !== "" && song
                && String(song.id) === playlistPage.currentSongId
    }

    function isDownloaded(song) {
        var tick = playlistPage.downloadTick // 已下载列表变化时触发刷新
        if (tick < 0 || !song) return false
        if (song.downloaded === true) return true
        var ids = playlistPage.downloadedIds || []
        for (var i = 0; i < ids.length; ++i) {
            if (String(ids[i]) === String(song.id)) return true
        }
        return false
    }

    // 背景
    Image {
        anchors.fill: parent
        source: Theme.bgSource(0)
        sourceSize.width: 320; sourceSize.height: 170
        smooth: false
    }

    // ══════════════════════════════════════════════
    // 合并头部：返回 + 封面 + 歌单信息 + 播放 / 下载
    // ══════════════════════════════════════════════
    Rectangle {
        id: header
        x: 0; y: 0; width: parent.width; height: 50
        color: "#141824"
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#1A1E2C" }
            GradientStop { position: 1.0; color: "#111521" }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width; height: 1
            color: Theme.cLine
        }

        Rectangle {
            id: backBtn
            x: 8; y: 11; width: 28; height: 28; radius: 14
            color: backMouse.pressed ? Theme.cSurface2 : "#1D2332"
            border.width: 1; border.color: Theme.cBorder
            AppIcon { anchors.centerIn: parent; size: 14; name: "chevron-left"; color: Theme.cText }
            MouseArea {
                id: backMouse
                anchors.fill: parent
                anchors.margins: -2
                onClicked: playlistPage.backClicked()
            }
        }

        CoverArt {
            x: 42; y: 7; width: 36; height: 36; radius: 9
            source: playlistPage.coverImgUrl
            fallbackA: "#C2483F"; fallbackB: "#4A1917"
        }

        Text {
            x: 84; y: 6; width: 138
            text: playlistPage.playlistName
            color: Theme.cBright
            font.pixelSize: Theme.fsBody
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
            renderType: Theme.textRender
            elide: Text.ElideRight
            maximumLineCount: 1
        }
        Text {
            x: 84; y: 23; width: 138
            text: playlistPage.loading
                  ? "加载中…"
                  : ((playlistPage.playCount > 0 ? playlistPage.formatCount(playlistPage.playCount) + " 播放 · " : "")
                     + playlistPage.songs.length + " 首")
            color: Theme.cSub
            font.pixelSize: Theme.fsCap
            font.family: Theme.fontFamily
            renderType: Theme.textRender
            elide: Text.ElideRight
            maximumLineCount: 1
        }

        // 播放全部
        Rectangle {
            id: playAllBtn
            x: 226; y: 11; width: 52; height: 28; radius: 14
            opacity: playlistPage.songs.length > 0 ? 1.0 : 0.45
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "#F25F55" }
                GradientStop { position: 1.0; color: "#D13A32" }
            }
            border.width: 1; border.color: "#66FFA69F"
            scale: playAllMouse.pressed ? 0.94 : 1.0
            Behavior on scale { NumberAnimation { duration: 80 } }
            Row {
                anchors.centerIn: parent
                spacing: 3
                AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 10; name: "play"; color: "#FFFFFF"; filled: true
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "播放"
                    color: "#FFFFFF"
                    font.pixelSize: Theme.fsSub
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    renderType: Theme.textRender
                }
            }
            MouseArea {
                id: playAllMouse
                anchors.fill: parent
                anchors.margins: -2
                enabled: playlistPage.songs.length > 0
                onClicked: playlistPage.playAll(playlistPage.songs)
            }
        }

        // 下载歌单
        Rectangle {
            id: downloadBtn
            visible: !playlistPage.batchDownloading
            x: 282; y: 11; width: 28; height: 28; radius: 14
            color: downloadMouse.pressed ? Theme.cSurface3 : Theme.cSurface2
            border.width: 1; border.color: Theme.cBorderHi
            scale: downloadMouse.pressed ? 0.93 : 1.0
            Behavior on scale { NumberAnimation { duration: 80 } }
            AppIcon {
                anchors.centerIn: parent
                size: 14; name: "download"
                color: playlistPage.songs.length > 0 ? Theme.cRedSoft : Theme.cOff
            }
            MouseArea {
                id: downloadMouse
                anchors.fill: parent
                anchors.margins: -2
                enabled: playlistPage.songs.length > 0
                onClicked: playlistPage.startBatchDownload()
            }
        }
    }

    // ══════════════════════════════════════════════
    // 批量下载进度（B 站风格：状态 + 文件名 + 百分比 + 流光进度条）
    // ══════════════════════════════════════════════
    DownloadBar {
        id: downloadBar
        visible: playlistPage.batchDownloading || playlistPage.batchJustDone
        x: 8; y: 54
        width: parent.width - 16
        height: 50
        title: playlistPage.batchTitle
        detail: playlistPage.batchDetail
        progress: playlistPage.batchOverall
        phase: playlistPage.batchState
    }

    // ── 空 / 加载状态 ──
    Column {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 20
        spacing: 8
        visible: playlistPage.songs.length === 0

        Rectangle {
            width: 42; height: 42; radius: 21
            color: Theme.cSurface
            border.width: 1; border.color: Theme.cBorder
            anchors.horizontalCenter: parent.horizontalCenter
            Text {
                anchors.centerIn: parent
                text: playlistPage.loading ? "…" : "♪"
                color: Theme.cOff
                font.pixelSize: 18
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: playlistPage.loading ? "正在加载歌单…" : "这个歌单还没有歌曲"
            color: Theme.cSub
            font.pixelSize: Theme.fsBody
            font.family: Theme.fontFamily
            renderType: Theme.textRender
        }
    }

    // ══════════════════════════════════════════════
    // 歌曲列表
    // ══════════════════════════════════════════════
    ListView {
        id: songList
        anchors.top: downloadBar.visible ? downloadBar.bottom : header.bottom
        anchors.topMargin: 6
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        clip: true
        cacheBuffer: 320
        visible: playlistPage.songs.length > 0
        model: playlistPage.songs
        spacing: 3
        boundsBehavior: Flickable.StopAtBounds

        header: Item { width: 1; height: 0 }
        footer: Item { width: 1; height: 6 }

        delegate: Rectangle {
            id: songItem
            x: 8
            width: songList.width - 16
            height: 42
            radius: 10
            color: songItem.playingHere ? Theme.cRedTint
                   : (songMouse.pressed ? Theme.cSurface2 : "#151925")
            border.width: 1
            border.color: songItem.playingHere ? Theme.cRedLine : Theme.cBorder

            readonly property bool playingHere: playlistPage.isCurrentSong(modelData) && playlistPage.playing
            readonly property bool current: playlistPage.isCurrentSong(modelData)
            readonly property bool downloaded: playlistPage.isDownloaded(modelData)

            Behavior on color { ColorAnimation { duration: 80 } }

            // 封面 / 序号
            Item {
                x: 7; y: 6
                width: 30; height: 30

                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: Theme.cSurface2
                    visible: !modelData.cover
                    Text {
                        anchors.centerIn: parent
                        visible: !songItem.playingHere
                        text: index + 1
                        color: index < 3 ? Theme.cRedSoft : Theme.cOff
                        font.pixelSize: Theme.fsSub
                        font.weight: index < 3 ? Font.Bold : Font.Normal
                        font.family: Theme.fontFamily
                        renderType: Theme.textRender
                    }
                    Row {
                        visible: songItem.playingHere
                        anchors.centerIn: parent
                        spacing: 2
                        Rectangle { width: 2; height: 7; radius: 1; color: Theme.cRed }
                        Rectangle { width: 2; height: 12; radius: 1; color: Theme.cRed }
                        Rectangle { width: 2; height: 9; radius: 1; color: Theme.cRed }
                    }
                }
                CoverArt {
                    anchors.fill: parent
                    radius: 8
                    visible: !!modelData.cover
                    source: modelData.cover || ""
                    fallbackA: "#3B7BB8"; fallbackB: "#1B2A44"
                }
                // 已下载标记
                Rectangle {
                    visible: songItem.downloaded
                    width: 9; height: 9; radius: 4.5
                    color: Theme.cGreen
                    border.width: 1; border.color: Theme.cBg
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: -2
                    anchors.bottomMargin: -2
                }
            }

            Column {
                x: 45; y: 5
                width: parent.width - 45 - 36
                spacing: 1

                Text {
                    width: parent.width
                    text: modelData.name || ""
                    color: songItem.current ? Theme.cRedSoft : Theme.cBright
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                Text {
                    width: parent.width
                    text: (modelData.artist || "未知歌手") + (modelData.album ? " · " + modelData.album : "")
                    color: Theme.cSub
                    font.pixelSize: Theme.fsCap
                    font.family: Theme.fontFamily
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }

            // 播放按钮
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: 26; height: 26; radius: 13
                color: playBtnMouse.pressed ? Theme.primaryDark : Theme.cRed
                AppIcon {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: 1
                    size: 10; name: "play"; color: "#FFFFFF"; filled: true
                }
                MouseArea {
                    id: playBtnMouse
                    anchors.fill: parent
                    anchors.margins: -3
                    onClicked: playlistPage.playSong(modelData, playlistPage.songs)
                }
            }

            MouseArea {
                id: songMouse
                z: -1
                anchors.fill: parent
                onClicked: playlistPage.playSong(modelData, playlistPage.songs)
            }
        }
    }

    Timer {
        id: doneHideTimer
        interval: 1600
        onTriggered: playlistPage.batchJustDone = false
    }

    function load(id) {
        if (!id) return
        if (playlistPage.loading && playlistPage.playlistId === id) return
        playlistPage.playlistId = id
        playlistPage.loading = true
        playlistPage.songs = []
        playlistPage.coverImgUrl = ""
        playlistPage.playCount = 0
        doneHideTimer.stop()
        playlistPage.batchDownloading = false
        playlistPage.batchJustDone = false

        if (id === "daily") {
            playlistPage.playlistName = "每日推荐"
            ApiClient.dailyRecommend(function(d) {
                playlistPage.loading = false
                if (d && d.code === 200 && d.data && d.data.dailySongs) {
                    parseSongs(d.data.dailySongs)
                }
            }, function(e) { playlistPage.loading = false })
        } else if (id === "recent") {
            playlistPage.playlistName = "最近播放"
            ApiClient.recentSong(100, function(d) {
                playlistPage.loading = false
                if (d && d.code === 200 && d.data) parseRecentSongs(d.data)
            }, function(e) { playlistPage.loading = false })
        } else if (id === "fm") {
            playlistPage.playlistName = "私人 FM"
            loadFMTracks(0, [])
        } else if (id.indexOf("artist_") === 0) {
            playlistPage.playlistName = "歌手"
            ApiClient.artistSongs(id.substring(7), function(d) {
                playlistPage.loading = false
                if (d && d.code === 200) {
                    var artist = d.artist || {}
                    playlistPage.playlistName = (artist.name || "歌手") + " · 热门歌曲"
                    playlistPage.coverImgUrl = artist.img1v1Url || artist.picUrl || ""
                    playlistPage.playCount = 0
                    parseSongs(d.hotSongs || [])
                }
            }, function(e) { playlistPage.loading = false })
        } else if (id.indexOf("album_") === 0) {
            playlistPage.playlistName = "专辑"
            ApiClient.albumSongs(id.substring(6), function(d) {
                playlistPage.loading = false
                if (d && d.code === 200) {
                    var album = d.album || {}
                    playlistPage.playlistName = album.name || "专辑"
                    playlistPage.coverImgUrl = album.picUrl || ""
                    playlistPage.playCount = 0
                    parseSongs(d.songs || [])
                }
            }, function(e) { playlistPage.loading = false })
        } else if (id.indexOf("top_") === 0) {
            ApiClient.topListDetail(id.substring(4), function(d) {
                playlistPage.loading = false
                if (d && d.code === 200 && d.playlist) {
                    playlistPage.playlistName = d.playlist.name
                    playlistPage.coverImgUrl = d.playlist.coverImgUrl || d.playlist.picUrl || ""
                    playlistPage.playCount = d.playlist.playCount || 0
                    parseSongs(d.playlist.tracks || [])
                }
            }, function(e) { playlistPage.loading = false })
        } else {
            ApiClient.playlistDetail(id, function(d) {
                playlistPage.loading = false
                if (d && d.code === 200 && d.playlist) {
                    playlistPage.playlistName = d.playlist.name
                    playlistPage.coverImgUrl = d.playlist.coverImgUrl || d.playlist.picUrl || ""
                    playlistPage.playCount = d.playlist.playCount || 0
                    parseSongs(d.playlist.tracks || [])
                }
            }, function(e) { playlistPage.loading = false })
        }
    }

    function parseSongs(tracks) {
        playlistPage.songs = Fmt.parseSongs(tracks, 50)
    }

    function parseRecentSongs(items) {
        var tracks = []
        for (var i = 0; i < items.length; i++) {
            if (items[i].song) tracks.push(items[i].song)
        }
        parseSongs(tracks)
    }

    function loadFMTracks(round, tracks) {
        if (round >= 3) {
            playlistPage.loading = false
            parseSongs(tracks)
            return
        }
        ApiClient.personalFM(function(d) {
            var nextTracks = tracks
            if (d && d.code === 200 && d.data) nextTracks = tracks.concat(d.data)
            loadFMTracks(round + 1, nextTracks)
        }, function(e) {
            playlistPage.loading = false
            parseSongs(tracks)
        })
    }

    // ── 批量下载 ──
    function startBatchDownload() {
        if (playlistPage.songs.length === 0 || playlistPage.batchDownloading) return
        var taskList = []
        for (var i = 0; i < playlistPage.songs.length; i++) {
            var s = playlistPage.songs[i]
            taskList.push({ id: s.id, name: s.name, artist: s.artist, folder: playlistPage.playlistName })
        }
        doneHideTimer.stop()
        playlistPage.batchJustDone = false
        playlistPage.batchTotal = taskList.length
        playlistPage.batchDone = 0
        playlistPage.batchFailed = 0
        playlistPage.batchCurrentProgress = 0
        playlistPage.batchCurrentName = taskList[0].name
        playlistPage.batchDownloading = true

        ApiClient.batchStart(taskList, function(d) {
            if (d && d.code === 200) {
                batchStatusTimer.start()
            } else {
                playlistPage.batchDownloading = false
                playlistPage.toastMessage("批量下载启动失败，请稍后重试")
            }
        }, function(e) {
            playlistPage.batchDownloading = false
            playlistPage.toastMessage("批量下载启动失败：" + e)
        })
    }

    function finishBatch() {
        batchStatusTimer.stop()
        batchStatusTimer.running = false
        if (!playlistPage.batchDownloading) return
        playlistPage.batchDownloading = false
        playlistPage.batchJustDone = true
        doneHideTimer.restart()
        if (playlistPage.batchFailed >= playlistPage.batchTotal && playlistPage.batchTotal > 0) {
            playlistPage.toastMessage("批量下载失败，请检查网络")
        } else if (playlistPage.batchFailed > 0) {
            playlistPage.toastMessage("下载完成：" + playlistPage.batchDone + " 首成功，" + playlistPage.batchFailed + " 首失败")
        } else {
            playlistPage.toastMessage("下载完成：共 " + playlistPage.batchDone + " 首")
        }
        playlistPage.batchFinished()
    }

    function checkBatchStatus() {
        ApiClient.batchStatus(function(d) {
            if (d && d.code === 200 && d.status) {
                var s = d.status
                playlistPage.batchDone = (s.done || 0) + (s.skipped || 0)
                playlistPage.batchFailed = s.failed || 0
                playlistPage.batchCurrentName = s.currentName || ""
                if (s.finished || s.cancelled || !s.running) {
                    playlistPage.batchCurrentProgress = 0
                    finishBatch()
                }
            }
        }, function(e) {})
        ApiClient.transferStatus(function(d) {
            if (d && d.code === 200 && d.status && d.status.action === "download") {
                var s = d.status
                playlistPage.batchCurrentProgress = s.total > 0
                        ? Math.max(0, Math.min(1, s.done / s.total)) : 0
            }
        }, function(e) {})
    }

    Timer {
        id: batchStatusTimer
        interval: 1000
        repeat: true
        onTriggered: playlistPage.checkBatchStatus()
    }
}
