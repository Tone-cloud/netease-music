import QtQuick 2.15
import "../components"
import "../components/Format.js" as Fmt

// 歌单详情：Bili 风格紧凑单行头部（44px）+ B 站风格下载进度 + 按需加载的歌曲列表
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
    signal downloadRequested()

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
    property var downloadedLevels: ({})
    property var pathResolver: null
    property int downloadTick: 0

    // 批量下载状态
    property bool batchDownloading: false
    property bool batchJustDone: false
    property bool batchPaused: false
    property bool batchCancelled: false
    property int batchTotal: 0
    property int batchDone: 0
    property int batchFailed: 0
    property int batchUpgraded: 0
    property int batchSession: 0
    property real batchSpeed: 0
    property string batchCurrentName: ""
    property real batchCurrentProgress: 0
    property string batchQuality: "standard"

    // 列表滚动时暂停封面加载；停止 130ms 后恢复
    property bool imagesActive: true

    readonly property string batchQualityLabel: Fmt.levelLabel(batchQuality)
    readonly property real batchOverall: {
        if (batchTotal <= 0) return 0
        if (!batchDownloading) return 1
        return Math.max(0, Math.min(1, (batchDone + batchCurrentProgress) / batchTotal))
    }
    readonly property string batchTitle: {
        if (batchDownloading) {
            if (batchPaused) return "已暂停 " + Math.min(batchDone + 1, batchTotal) + "/" + batchTotal
            return "正在下载 " + Math.min(batchDone + 1, batchTotal) + "/" + batchTotal
        }
        if (batchFailed >= batchTotal && batchTotal > 0)
            return "下载失败"
        return "下载完成 · " + batchDone + " 首" + (batchUpgraded > 0 ? "（升级 " + batchUpgraded + "）" : "")
                + (batchFailed > 0 ? "，失败 " + batchFailed : "")
    }
    readonly property string batchDetail: {
        if (batchDownloading)
            return batchQualityLabel + " · " + (batchCurrentName !== "" ? batchCurrentName : "准备中…")
        return batchFailed >= batchTotal && batchTotal > 0
                ? "请检查网络后重试"
                : (batchQualityLabel + " · 歌单「" + playlistName + "」")
    }
    readonly property string batchState: {
        if (batchDownloading) return batchPaused ? "paused" : "running"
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
        if (song.localPath && song.localPath !== "") return true
        if (playlistPage.pathResolver) {
            var p = playlistPage.pathResolver(song)
            if (p !== undefined && p !== null && p !== "") return true
        }
        var ids = playlistPage.downloadedIds || []
        for (var i = 0; i < ids.length; ++i) {
            if (String(ids[i]) === String(song.id)) return true
        }
        return false
    }

    function songLevel(song) {
        var tick = playlistPage.downloadTick
        if (tick < 0 || !song) return ""
        if (song.level && song.level !== "") return Fmt.normalizeLevel(song.level)
        var map = playlistPage.downloadedLevels || ({})
        var byId = map[String(song.id)]
        if (byId) return Fmt.normalizeLevel(byId)
        return ""
    }

    Timer {
        id: imageResumeTimer
        interval: 130
        repeat: false
        onTriggered: playlistPage.imagesActive = true
    }

    function deferImages() {
        imageResumeTimer.stop()
        playlistPage.imagesActive = false
    }

    function resumeImagesSoon() {
        imageResumeTimer.restart()
    }

    // 背景
    Image {
        anchors.fill: parent
        source: Theme.bgSource(0)
        sourceSize.width: 320; sourceSize.height: 170
        smooth: false
    }

    // ══════════════════════════════════════════════
    // 紧凑头部：返回 + 封面 + 歌单信息 + 播放 / 下载
    // ══════════════════════════════════════════════
    Rectangle {
        id: header
        x: 0; y: 0; width: parent.width; height: 44
        color: Theme.bgSecondary
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width; height: 1
            color: Theme.withAlpha(Theme.cBorder, 0.75)
        }

        Rectangle {
            id: backBtn
            x: 4; y: 10; width: 30; height: 24; radius: 12
            color: backMouse.pressed ? Theme.withAlpha(Theme.primary, 0.20) : Theme.bgTertiary
            border.width: 1
            border.color: backMouse.pressed ? Theme.primary : Theme.border
            scale: backMouse.pressed ? 0.93 : 1.0
            Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
            AppIcon { anchors.centerIn: parent; size: 14; name: "chevron-left"; color: Theme.cText }
            MouseArea {
                id: backMouse
                anchors.fill: parent
                anchors.margins: -4
                onClicked: playlistPage.backClicked()
            }
        }

        CoverArt {
            x: 38; y: 8; width: 28; height: 28; radius: 7
            source: playlistPage.coverImgUrl
            fallbackA: "#C2483F"; fallbackB: "#4A1917"
        }

        Text {
            x: 72; y: 6; width: 148
            text: playlistPage.playlistName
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
            x: 72; y: 22; width: 148
            text: playlistPage.loading
                  ? "加载中…"
                  : ((playlistPage.playCount > 0 ? playlistPage.formatCount(playlistPage.playCount) + " 播放 · " : "")
                     + playlistPage.songs.length + " 首")
            color: Theme.cSub
            font.pixelSize: Theme.fsCap
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
            elide: Text.ElideRight
            maximumLineCount: 1
        }

        // 播放全部
        Rectangle {
            id: playAllBtn
            x: 224; y: 10; width: 52; height: 24; radius: 12
            opacity: playlistPage.songs.length > 0 ? 1.0 : 0.45
            color: playAllMouse.pressed ? Theme.primaryDark : Theme.cRed
            border.width: 1; border.color: Theme.withAlpha("#FFA69F", 0.4)
            scale: playAllMouse.pressed ? 0.94 : 1.0
            Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
            Row {
                anchors.centerIn: parent
                spacing: 3
                AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 9; name: "play"; color: "#FFFFFF"; filled: true
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "播放"
                    color: "#FFFFFF"
                    font.pixelSize: Theme.fsSub
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }
            MouseArea {
                id: playAllMouse
                anchors.fill: parent
                anchors.margins: -3
                enabled: playlistPage.songs.length > 0
                onClicked: playlistPage.playAll(playlistPage.songs)
            }
        }

        // 下载歌单（点击后选择音质）
        Rectangle {
            id: downloadBtn
            visible: !playlistPage.batchDownloading
            x: 282; y: 10; width: 28; height: 24; radius: 8
            color: downloadMouse.pressed ? Theme.border : Theme.bgTertiary
            border.width: 1
            border.color: playlistPage.songs.length > 0 ? Theme.withAlpha(Theme.primary, 0.48) : Theme.border
            scale: downloadMouse.pressed ? 0.93 : 1.0
            Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
            AppIcon {
                anchors.centerIn: parent
                size: 13; name: "download"
                color: playlistPage.songs.length > 0 ? Theme.cRedSoft : Theme.cOff
            }
            MouseArea {
                id: downloadMouse
                anchors.fill: parent
                anchors.margins: -3
                enabled: playlistPage.songs.length > 0
                onClicked: playlistPage.downloadRequested()
            }
        }
    }

    // ══════════════════════════════════════════════
    // 批量下载进度（B 站风格：状态 + 文件名 + 百分比 + 流光进度条）
    // ══════════════════════════════════════════════
    DownloadBar {
        id: downloadBar
        visible: playlistPage.batchDownloading || playlistPage.batchJustDone
        x: 8; y: 46
        width: parent.width - 16
        height: 46
        title: playlistPage.batchTitle
        detail: playlistPage.batchDetail
        progress: playlistPage.batchOverall
        speedText: playlistPage.batchPaused ? "已暂停" : Fmt.speed(playlistPage.batchSpeed)
        phase: playlistPage.batchState
        onTogglePauseClicked: playlistPage.toggleBatchPause()
    }

    // ── 加载骨架 ──
    ListSkeleton {
        visible: playlistPage.loading && playlistPage.songs.length === 0
        x: 8; y: 48; width: parent.width - 16
        variant: "song"; count: 3
    }

    // ── 空状态 ──
    Column {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 18
        spacing: 8
        visible: !playlistPage.loading && playlistPage.songs.length === 0

        Rectangle {
            width: 38; height: 38; radius: 19
            color: Theme.cSurface
            border.width: 1; border.color: Theme.cBorder
            anchors.horizontalCenter: parent.horizontalCenter
            AppIcon { anchors.centerIn: parent; size: 16; name: "music"; color: Theme.cOff }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "这个歌单还没有歌曲"
            color: Theme.cSub
            font.pixelSize: Theme.fsBody
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
    }

    // ══════════════════════════════════════════════
    // 歌曲列表
    // ══════════════════════════════════════════════
    ListView {
        id: songList
        anchors.top: downloadBar.visible ? downloadBar.bottom : header.bottom
        anchors.topMargin: 4
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        anchors.bottomMargin: 2
        clip: true
        cacheBuffer: 92
        reuseItems: true
        visible: playlistPage.songs.length > 0
        model: playlistPage.songs
        spacing: 3
        boundsBehavior: Flickable.StopAtBounds
        onMovementStarted: playlistPage.deferImages()
        onFlickStarted: playlistPage.deferImages()
        onFlickEnded: playlistPage.resumeImagesSoon()
        onMovementEnded: playlistPage.resumeImagesSoon()

        header: Item { width: 1; height: 0 }
        footer: Item { width: 1; height: 4 }

        delegate: Rectangle {
            id: songItem
            width: songList.width
            height: 40
            radius: 9
            color: songItem.playingHere ? Theme.cRedTint
                   : (songMouse.pressed ? Theme.bgCardHover : Theme.bgCard)
            border.width: 1
            border.color: songItem.playingHere ? Theme.cRedLine : Theme.withAlpha(Theme.cBorder, 0.9)

            readonly property bool nearViewport: y + height >= songList.contentY - 24
                                                 && y <= songList.contentY + songList.height + 24
            readonly property bool playingHere: playlistPage.isCurrentSong(modelData) && playlistPage.playing
            readonly property bool current: playlistPage.isCurrentSong(modelData)
            readonly property bool downloaded: playlistPage.isDownloaded(modelData)
            readonly property string lvlShort: Fmt.levelShort(playlistPage.songLevel(modelData))
            readonly property bool hasLevel: downloaded && lvlShort !== ""

            Behavior on color { ColorAnimation { duration: 80 } }

            // 封面 / 序号
            Item {
                x: 6; y: 6
                width: 28; height: 28

                Rectangle {
                    anchors.fill: parent
                    radius: 7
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
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                    Row {
                        visible: songItem.playingHere
                        anchors.centerIn: parent
                        spacing: 2
                        Rectangle { width: 2; height: 6; radius: 1; color: Theme.cRed }
                        Rectangle { width: 2; height: 11; radius: 1; color: Theme.cRed }
                        Rectangle { width: 2; height: 8; radius: 1; color: Theme.cRed }
                    }
                }
                CoverArt {
                    anchors.fill: parent
                    radius: 7
                    visible: !!modelData.cover
                    active: playlistPage.imagesActive && songItem.nearViewport
                    source: modelData.cover || ""
                    fallbackA: "#3B7BB8"; fallbackB: "#1B2A44"
                }
                // 已下载标记
                Rectangle {
                    visible: songItem.downloaded
                    width: 8; height: 8; radius: 4
                    color: Theme.cGreen
                    border.width: 1; border.color: Theme.cBg
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: -2
                    anchors.bottomMargin: -2
                }
            }

            Column {
                x: 42; y: 4
                width: parent.width - 42 - (songItem.hasLevel ? 86 : 36)
                spacing: 0

                Text {
                    width: parent.width
                    text: modelData.name || ""
                    color: songItem.current ? Theme.cRedSoft : Theme.cText
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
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
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }

            // 已下载音质徽标（短标签）
            Rectangle {
                visible: songItem.hasLevel
                anchors.right: parent.right
                anchors.rightMargin: 36
                anchors.verticalCenter: parent.verticalCenter
                width: lvlLabel.implicitWidth + 10
                height: 15
                radius: 7
                color: Theme.withAlpha(Theme.cGreen, 0.14)
                border.width: 1
                border.color: Theme.withAlpha(Theme.cGreen, 0.36)
                Text {
                    id: lvlLabel
                    anchors.centerIn: parent
                    text: songItem.lvlShort
                    color: Theme.cGreen
                    font.pixelSize: Theme.fsMini
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }

            // 播放按钮
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 7
                anchors.verticalCenter: parent.verticalCenter
                width: 24; height: 24; radius: 12
                color: playBtnMouse.pressed ? Theme.primaryDark : Theme.cRed
                AppIcon {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: 1
                    size: 9; name: "play"; color: "#FFFFFF"; filled: true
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
        if (!playlistPage.batchDownloading) {
            doneHideTimer.stop()
            playlistPage.batchJustDone = false
        }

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

    // ── 批量下载（8 档音质，界面提供 6 档选项）──
    function startBatchDownload(level) {
        if (playlistPage.songs.length === 0 || playlistPage.batchDownloading) return
        level = Fmt.normalizeLevel(level)
        playlistPage.batchQuality = level
        var taskList = []
        for (var i = 0; i < playlistPage.songs.length; i++) {
            var s = playlistPage.songs[i]
            taskList.push({ id: s.id, name: s.name, artist: s.artist, folder: playlistPage.playlistName })
        }
        doneHideTimer.stop()
        playlistPage.batchJustDone = false
        playlistPage.batchPaused = false
        playlistPage.batchCancelled = false
        playlistPage.batchSpeed = 0
        playlistPage.batchUpgraded = 0
        playlistPage.batchSession = 0
        playlistPage.batchTotal = taskList.length
        playlistPage.batchDone = 0
        playlistPage.batchFailed = 0
        playlistPage.batchCurrentProgress = 0
        playlistPage.batchCurrentName = taskList[0].name
        playlistPage.batchDownloading = true

        ApiClient.batchStart(taskList, level, function(d) {
            if (d && d.code === 200) {
                playlistPage.batchSession = d.session || 0
                batchStatusTimer.restart()
            } else {
                playlistPage.batchDownloading = false
                playlistPage.toastMessage((d && d.msg) ? ("批量下载启动失败：" + d.msg) : "批量下载启动失败，请稍后重试")
            }
        }, function(e) {
            playlistPage.batchDownloading = false
            playlistPage.toastMessage("批量下载启动失败：" + e)
        })
    }

    function toggleBatchPause() {
        if (!playlistPage.batchDownloading) return
        if (playlistPage.batchPaused) {
            playlistPage.batchPaused = false
            ApiClient.resumeDownload(function(d) {
                playlistPage.batchPaused = false
            }, function(e) {
                playlistPage.batchPaused = true
                playlistPage.toastMessage("继续下载失败：" + e)
            })
        } else {
            playlistPage.batchPaused = true
            ApiClient.pauseDownload(function(d) {
                playlistPage.batchPaused = true
            }, function(e) {
                playlistPage.batchPaused = false
                playlistPage.toastMessage("暂停失败：" + e)
            })
        }
    }

    function finishBatch() {
        batchStatusTimer.stop()
        batchStatusTimer.running = false
        if (!playlistPage.batchDownloading) return
        playlistPage.batchDownloading = false
        playlistPage.batchPaused = false
        playlistPage.batchSpeed = 0
        playlistPage.batchJustDone = true
        doneHideTimer.restart()
        if (playlistPage.batchCancelled) {
            playlistPage.toastMessage("已取消批量下载")
        } else if (playlistPage.batchFailed >= playlistPage.batchTotal && playlistPage.batchTotal > 0) {
            playlistPage.toastMessage("批量下载失败，请检查网络")
        } else if (playlistPage.batchFailed > 0) {
            playlistPage.toastMessage("下载完成：" + playlistPage.batchDone + " 首成功，" + playlistPage.batchFailed + " 首失败")
        } else {
            playlistPage.toastMessage("下载完成：共 " + playlistPage.batchDone + " 首（" + playlistPage.batchQualityLabel + "）")
        }
        playlistPage.batchFinished()
    }

    function checkBatchStatus() {
        ApiClient.batchStatus(function(d) {
            if (d && d.code === 200 && d.status) {
                var s = d.status
                // 仅接收当前批次的状态，忽略上一轮残留任务
                if (playlistPage.batchSession > 0 && s.session > 0 && s.session !== playlistPage.batchSession)
                    return
                playlistPage.batchDone = (s.done || 0) + (s.skipped || 0)
                playlistPage.batchUpgraded = s.upgraded || 0
                playlistPage.batchFailed = s.failed || 0
                playlistPage.batchPaused = s.paused === true
                playlistPage.batchSpeed = s.paused === true ? 0 : (s.speed || 0)
                playlistPage.batchCancelled = s.cancelled === true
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
                if (playlistPage.batchDownloading) {
                    if (s.speed !== undefined && s.speed >= 0) playlistPage.batchSpeed = s.speed || 0
                }
            }
        }, function(e) {})
    }

    Timer {
        id: batchStatusTimer
        interval: 500
        repeat: true
        onTriggered: playlistPage.checkBatchStatus()
    }
}
