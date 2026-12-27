import QtQuick 2.12
import "../components"

Rectangle {
    id: playlistPage
    objectName: "playlist"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.bgPrimary

    signal backClicked()
    signal playSong(var song, var contextSongs)
    signal playAll(var songs)
    signal loaded(var item)

    property string playlistId: ""
    property string playlistName: "歌单"
    property string coverImgUrl: ""
    property int playCount: 0
    property var songs: []
    property bool loading: false

    // 批量下载状态
    property bool batchDownloading: false
    property int batchTotal: 0
    property int batchDone: 0
    property int batchFailed: 0
    property string batchCurrentName: ""
    property real batchCurrentProgress: 0

    Component.onCompleted: playlistPage.loaded(playlistPage)

    // ── 顶部栏 ──
    Rectangle {
        id: topBar
        width: parent.width
        height: Theme.titleBarHeight
        color: Theme.bgSecondary

        Rectangle {
            width: parent.width
            height: Theme.px(1)
            anchors.bottom: parent.bottom
            color: Theme.borderLight
        }

        Row {
            anchors.fill: parent
            anchors.leftMargin: Theme.px(6)
            anchors.rightMargin: Theme.px(6)
            spacing: Theme.px(4)

            Rectangle {
                width: Theme.px(22)
                height: Theme.px(22)
                anchors.verticalCenter: parent.verticalCenter
                color: backMouse.pressed ? Theme.withAlpha(Theme.primary, 0.2) : "transparent"
                radius: Theme.radiusSmall

                Text {
                    anchors.centerIn: parent
                    text: "<"
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontNormal
                    font.bold: true
                    font.family: Theme.fontFamily
                }

                MouseArea {
                    id: backMouse
                    anchors.fill: parent
                    anchors.margins: Theme.px(-3)
                    onClicked: playlistPage.backClicked()
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: playlistPage.playlistName
                color: Theme.textPrimary
                font.pixelSize: Theme.fontNormal
                font.bold: true
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                width: parent.width - Theme.px(40)
            }
        }
    }

    // ── 歌单信息+操作栏（合并，节省空间）──
    Rectangle {
        id: infoBar
        width: parent.width
        height: Theme.px(44)
        color: Theme.bgSecondary
        anchors.top: topBar.bottom

        Rectangle {
            width: parent.width
            height: Theme.px(1)
            anchors.bottom: parent.bottom
            color: Theme.borderLight
        }

        Row {
            anchors.fill: parent
            anchors.leftMargin: Theme.px(8)
            anchors.rightMargin: Theme.px(8)
            spacing: Theme.px(8)

            // 封面
            Rectangle {
                width: Theme.px(32)
                height: Theme.px(32)
                radius: Theme.radiusSmall
                clip: true
                color: Theme.bgTertiary
                anchors.verticalCenter: parent.verticalCenter

                Image {
                    id: coverImage
                    anchors.fill: parent
                    source: playlistPage.coverImgUrl
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    sourceSize.width: Theme.px(64)
                    sourceSize.height: Theme.px(64)
                }

                Text {
                    anchors.centerIn: parent
                    text: "♪"
                    color: Theme.textTertiary
                    font.pixelSize: Theme.fontMedium
                    visible: !coverImage.status || coverImage.status === Image.Error
                }
            }

            // 歌单信息
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(1)
                width: parent.width - Theme.px(32) - Theme.px(8) - Theme.px(80)

                Text {
                    text: playlistPage.playlistName
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                    font.family: Theme.fontFamily
                    elide: Text.ElideRight
                    width: parent.width
                    maximumLineCount: 1
                }

                Text {
                    text: (playlistPage.playCount > 0 ? formatCount(playlistPage.playCount) + "次  ·  " : "") + playlistPage.songs.length + "首"
                    color: Theme.textTertiary
                    font.pixelSize: Theme.fontTiny
                    font.family: Theme.fontFamily
                }
            }

            // 操作按钮组：播放全部 + 下载
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)

                // 播放全部按钮（紧凑）
                Rectangle {
                    width: Theme.px(46)
                    height: Theme.px(26)
                    color: playAllMouse.pressed ? Theme.primaryDark : Theme.primary
                    radius: Theme.radiusRound

                    scale: playAllMouse.pressed ? 0.93 : 1.0
                    Behavior on scale { NumberAnimation { duration: 80 } }

                    Text {
                        anchors.centerIn: parent
                        text: "▶全部"
                        color: Theme.textOnPrimary
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        font.bold: true
                    }

                    MouseArea {
                        id: playAllMouse
                        anchors.fill: parent
                        onClicked: if (playlistPage.songs.length > 0) playlistPage.playAll(playlistPage.songs)
                    }
                }

                // 下载全部按钮
                Rectangle {
                    width: Theme.px(28)
                    height: Theme.px(26)
                    color: downloadMouse.pressed ? Theme.withAlpha(Theme.primary, 0.3) : Theme.bgCard
                    border.color: Theme.primary
                    border.width: 0.5
                    radius: Theme.radiusRound
                    visible: !playlistPage.batchDownloading

                    scale: downloadMouse.pressed ? 0.93 : 1.0
                    Behavior on scale { NumberAnimation { duration: 80 } }

                    Text {
                        anchors.centerIn: parent
                        text: "↓"
                        color: Theme.primary
                        font.pixelSize: Theme.fontNormal
                        font.bold: true
                        font.family: Theme.fontFamily
                    }

                    MouseArea {
                        id: downloadMouse
                        anchors.fill: parent
                        anchors.margins: Theme.px(-3)
                        onClicked: {
                            console.log("[playlist] 开始批量下载")
                            playlistPage.startBatchDownload()
                        }
                    }
                }

                // 下载中状态（显示进度数字）
                Rectangle {
                    width: Theme.px(44)
                    height: Theme.px(26)
                    color: Theme.withAlpha(Theme.primary, 0.15)
                    border.color: Theme.primary
                    border.width: 0.5
                    radius: Theme.radiusRound
                    visible: playlistPage.batchDownloading

                    Text {
                        anchors.centerIn: parent
                        text: playlistPage.batchDone + "/" + playlistPage.batchTotal
                        color: Theme.primary
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        font.bold: true
                    }
                }
            }
        }
    }

    // ── 批量下载进度条（浮动，不占列表空间）──
    Rectangle {
        id: batchProgressBar
        width: parent.width
        height: Theme.px(22)
        color: Theme.withAlpha(Theme.primary, 0.15)
        anchors.top: infoBar.bottom
        visible: playlistPage.batchDownloading
        z: 10

        Rectangle {
            id: batchProgressFill
            height: parent.height
            color: Theme.withAlpha(Theme.primary, 0.4)
            width: playlistPage.batchTotal > 0 ? ((playlistPage.batchDone + playlistPage.batchCurrentProgress) / playlistPage.batchTotal) * parent.width : 0
        }

        Text {
            anchors.centerIn: parent
            text: "下载 " + playlistPage.batchDone + "/" + playlistPage.batchTotal + "  " + Math.round(playlistPage.batchCurrentProgress * 100) + "%" + (playlistPage.batchCurrentName ? "  " + playlistPage.batchCurrentName : "")
            color: Theme.textPrimary
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
        }
    }

    // ── 加载状态 ──
    Text {
        anchors.centerIn: parent
        anchors.topMargin: Theme.px(44)
        text: playlistPage.loading ? "加载中..." : "暂无歌曲"
        color: Theme.textTertiary
        font.pixelSize: Theme.fontSmall
        font.family: Theme.fontFamily
        visible: playlistPage.songs.length === 0
    }

    // ── 歌曲列表（占满剩余空间）──
    ListView {
        id: songList
        anchors.top: infoBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        clip: true
        cacheBuffer: Theme.px(300)
        visible: playlistPage.songs.length > 0
        model: playlistPage.songs
        spacing: Theme.px(0)

        delegate: Rectangle {
            id: songItem
            width: parent.width
            height: Theme.px(46)
            radius: Theme.radiusMedium
            color: songMouse.pressed ? Theme.bgCardHover : (index % 2 === 0 ? Theme.bgPrimary : Theme.bgCard)
            anchors.leftMargin: Theme.px(4)
            anchors.rightMargin: Theme.px(4)
            border.color: Theme.borderLight
            border.width: 0

            Behavior on color { ColorAnimation { duration: 80 } }

            Row {
                anchors.fill: parent
                anchors.leftMargin: Theme.px(10)
                anchors.rightMargin: Theme.px(10)
                spacing: Theme.px(10)

                // 序号
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: index + 1
                    color: index < 3 ? Theme.primary : Theme.textTertiary
                    font.pixelSize: Theme.fontSmall
                    font.family: Theme.fontFamily
                    font.bold: index < 3
                    width: Theme.px(18)
                    horizontalAlignment: Text.AlignHCenter
                }

                // 封面
                Rectangle {
                    width: Theme.px(32)
                    height: Theme.px(32)
                    radius: Theme.px(8)
                    clip: true
                    color: Theme.bgTertiary
                    anchors.verticalCenter: parent.verticalCenter

                    Image {
                        anchors.fill: parent
                        source: modelData.cover || ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        sourceSize.width: Theme.px(64)
                        sourceSize.height: Theme.px(64)
                    }

                    // 已下载标记
                    Rectangle {
                        width: Theme.px(10)
                        height: Theme.px(10)
                        radius: Theme.px(5)
                        color: Theme.primary
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.rightMargin: Theme.px(-2)
                        anchors.bottomMargin: Theme.px(-2)
                        visible: modelData.downloaded === true
                        border.color: Theme.bgCard
                        border.width: 1
                    }
                }

                // 歌曲信息
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - Theme.px(18) - Theme.px(32) - Theme.px(10) - Theme.px(28) - Theme.px(20)
                    spacing: Theme.px(2)

                    Text {
                        text: modelData.name
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontSmall
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                        width: parent.width
                        maximumLineCount: 1
                    }
                    Text {
                        text: modelData.artist + (modelData.album ? "  ·  " + modelData.album : "")
                        color: Theme.textTertiary
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                        width: parent.width
                        maximumLineCount: 1
                    }
                }

                // 播放按钮
                Rectangle {
                    width: Theme.px(28)
                    height: Theme.px(28)
                    radius: Theme.px(14)
                    color: playBtnMouse.pressed ? Theme.primaryDark : Theme.primary
                    anchors.verticalCenter: parent.verticalCenter

                    scale: playBtnMouse.pressed ? 0.9 : 1.0
                    Behavior on scale { NumberAnimation { duration: 80 } }

                    Text {
                        anchors.centerIn: parent
                        text: "▶"
                        color: "white"
                        font.pixelSize: Theme.fontSmall
                        font.bold: true
                    }
                    MouseArea {
                        id: playBtnMouse
                        anchors.fill: parent
                        onClicked: playlistPage.playSong(modelData, playlistPage.songs)
                    }
                }
            }

            MouseArea {
                id: songMouse
                // 放到内容层下面，行内播放按钮才能收到点击并显示按压反馈
                z: -1
                anchors.fill: parent
                onClicked: playlistPage.playSong(modelData, playlistPage.songs)
            }
        }
    }

    // ── 工具函数 ──
    function formatCount(n) {
        if (n >= 100000000) return (n / 100000000).toFixed(1) + "亿"
        if (n >= 10000) return (n / 10000).toFixed(1) + "万"
        return n
    }

    // ── 加载歌单 ──
    function load(id) {
        if (!id) return
        playlistPage.playlistId = id
        playlistPage.loading = true
        playlistPage.songs = []
        playlistPage.coverImgUrl = ""
        playlistPage.playCount = 0

        if (id === "daily") {
            ApiClient.dailyRecommend(function(d) {
                playlistPage.loading = false
                playlistPage.playlistName = "每日推荐-" + todayString()
                if (d.code === 200 && d.data && d.data.dailySongs) {
                    parseSongs(d.data.dailySongs)
                }
            }, function(e) { playlistPage.loading = false })
        } else if (id === "recent") {
            ApiClient.recentSong(100, function(d) {
                playlistPage.loading = false
                playlistPage.playlistName = "最近播放"
                if (d.code === 200 && d.data) parseRecentSongs(d.data)
            }, function(e) { playlistPage.loading = false })
        } else if (id === "fm") {
            playlistPage.playlistName = "私人FM"
            loadFMTracks(0, [])
        } else if (id.indexOf("top_") === 0) {
            ApiClient.topListDetail(id.substring(4), function(d) {
                playlistPage.loading = false
                if (d.code === 200 && d.playlist) {
                    playlistPage.playlistName = d.playlist.name
                    playlistPage.coverImgUrl = d.playlist.coverImgUrl || d.playlist.picUrl || ""
                    playlistPage.playCount = d.playlist.playCount || 0
                    parseSongs(d.playlist.tracks || [])
                }
            }, function(e) { playlistPage.loading = false })
        } else {
            ApiClient.playlistDetail(id, function(d) {
                playlistPage.loading = false
                if (d.code === 200 && d.playlist) {
                    playlistPage.playlistName = d.playlist.name
                    playlistPage.coverImgUrl = d.playlist.coverImgUrl || d.playlist.picUrl || ""
                    playlistPage.playCount = d.playlist.playCount || 0
                    parseSongs(d.playlist.tracks || [])
                }
            }, function(e) { playlistPage.loading = false })
        }
    }

    function parseSongs(tracks) {
        var list = []
        for (var i = 0; i < Math.min(tracks.length, 50); i++) {
            var s = tracks[i]
            if (!s) continue
            var artists = []
            var artistList = s.ar || s.artists || []
            if (artistList) for (var j = 0; j < artistList.length; j++) artists.push(artistList[j].name)
            var album = s.al || s.album || {}
            list.push({
                id: s.id,
                name: s.name,
                artist: artists.join(" / "),
                album: album.name || "",
                duration: s.dt || s.duration || 0,
                cover: album.picUrl || album.pic || ""
            })
        }
        playlistPage.songs = list
    }

    function parseRecentSongs(items) {
        var tracks = []
        for (var i = 0; i < items.length; i++) {
            if (items[i].song) tracks.push(items[i].song)
        }
        parseSongs(tracks)
    }

    function loadFMTracks(round, tracks) {
        if (round >= 5) {
            playlistPage.loading = false
            parseSongs(tracks)
            return
        }
        ApiClient.personalFM(function(d) {
            var nextTracks = tracks
            if (d.code === 200 && d.data) nextTracks = tracks.concat(d.data)
            loadFMTracks(round + 1, nextTracks)
        }, function(e) {
            playlistPage.loading = false
            parseSongs(tracks)
        })
    }

    function todayString() {
        var d = new Date()
        function pad(n) { return n < 10 ? "0" + n : String(n) }
        return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate())
    }

    // ── 批量下载 ──
    function startBatchDownload() {
        if (playlistPage.songs.length === 0) return
        var taskList = []
        for (var i = 0; i < playlistPage.songs.length; i++) {
            var s = playlistPage.songs[i]
            taskList.push({ id: s.id, name: s.name, artist: s.artist, folder: playlistPage.playlistName })
        }
        playlistPage.batchTotal = taskList.length
        playlistPage.batchDone = 0
        playlistPage.batchFailed = 0
        playlistPage.batchCurrentProgress = 0
        playlistPage.batchCurrentName = taskList[0].name
        playlistPage.batchDownloading = true

        ApiClient.batchStart(taskList, function(d) {
            if (d.code === 200) {
                console.log("[batch] 开始批量下载，共", d.total, "首")
                batchStatusTimer.start()
            }
        }, function(e) {
            console.log("[batch] 启动失败:", e)
            playlistPage.batchDownloading = false
        })
    }

    function checkBatchStatus() {
        ApiClient.batchStatus(function(d) {
            if (d.code === 200 && d.status) {
                var s = d.status
                playlistPage.batchDone = s.done
                playlistPage.batchFailed = s.failed
                playlistPage.batchCurrentName = s.currentName || ""
                if (s.finished || s.cancelled || !s.running) {
                    playlistPage.batchDownloading = false
                    batchStatusTimer.stop()
                    console.log("[batch] 完成，成功:", s.done, "失败:", s.failed, "跳过:", s.skipped)
                }
            }
        }, function(e) {
            console.log("[batch] 查询状态失败:", e)
        })
        ApiClient.transferStatus(function(d) {
            if (d.code === 200 && d.status && d.status.action === "download") {
                var s = d.status
                playlistPage.batchCurrentProgress = s.total > 0 ? Math.max(0, Math.min(1, s.done / s.total)) : 0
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
