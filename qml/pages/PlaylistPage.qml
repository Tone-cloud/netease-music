import QtQuick 2.12
import "../components"

Rectangle {
    id: playlistPage
    objectName: "playlist"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.bgPrimary
    clip: true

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

    TopBar {
        id: topBar
        title: playlistPage.playlistName
        subtitle: playlistPage.loading ? "加载中..." : ("歌单 · " + playlistPage.songs.length + " 首")
        onBackClicked: playlistPage.backClicked()
    }

    // ── 歌单信息卡片 ──
    Rectangle {
        id: infoCard
        x: 8
        y: 32
        width: parent.width - 16
        height: 52
        radius: 12
        color: Theme.bgCard
        border.color: Theme.border
        border.width: 1
        clip: true

        // 左侧红色柔光装饰
        Rectangle {
            width: 70
            height: 70
            radius: 35
            x: -24
            y: -10
            color: Theme.withAlpha(Theme.primary, 0.16)
        }

        Row {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 8

            // 封面
            Rectangle {
                width: 40
                height: 40
                radius: 9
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
                    sourceSize.width: 80
                    sourceSize.height: 80
                }
                Text {
                    anchors.centerIn: parent
                    text: "♪"
                    color: "#CCFFFFFF"
                    font.pixelSize: Theme.fontBody
                    font.family: Theme.fontFamily
                    visible: playlistPage.coverImgUrl.length === 0 || coverImage.status === Image.Error
                }
            }

            // 信息
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 40 - 8 - 102
                spacing: 1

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
                    text: (playlistPage.playCount > 0 ? formatCount(playlistPage.playCount) + " 播放 · " : "")
                          + playlistPage.songs.length + " 首"
                    color: Theme.textTertiary
                    font.pixelSize: Theme.fontTiny
                    font.family: Theme.fontFamily
                    elide: Text.ElideRight
                    width: parent.width
                }
            }

            // 操作按钮
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                Rectangle {
                    width: 60
                    height: 28
                    radius: 14
                    color: playAllMouse.pressed ? Theme.primaryDark : Theme.primary
                    scale: playAllMouse.pressed ? 0.94 : 1.0
                    Behavior on scale { NumberAnimation { duration: 80 } }

                    Text {
                        anchors.centerIn: parent
                        text: "▶ 播放"
                        color: "white"
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        font.bold: true
                    }
                    MouseArea {
                        id: playAllMouse
                        anchors.fill: parent
                        anchors.margins: -2
                        enabled: playlistPage.songs.length > 0
                        onClicked: playlistPage.playAll(playlistPage.songs)
                    }
                }

                Rectangle {
                    width: 28
                    height: 28
                    radius: 14
                    color: downloadMouse.pressed ? Theme.withAlpha(Theme.primary, 0.35) : Theme.bgCardHover
                    border.color: Theme.primary
                    border.width: 1
                    visible: !playlistPage.batchDownloading

                    Text {
                        anchors.centerIn: parent
                        text: "↓"
                        color: Theme.primaryLight
                        font.pixelSize: Theme.fontBody
                        font.bold: true
                        font.family: Theme.fontFamily
                    }
                    MouseArea {
                        id: downloadMouse
                        anchors.fill: parent
                        anchors.margins: -2
                        onClicked: {
                            console.log("[playlist] 开始批量下载")
                            playlistPage.startBatchDownload()
                        }
                    }
                }

                Rectangle {
                    width: 46
                    height: 28
                    radius: 14
                    color: Theme.redSoft
                    border.color: Theme.redLine
                    border.width: 1
                    visible: playlistPage.batchDownloading

                    Text {
                        anchors.centerIn: parent
                        text: playlistPage.batchDone + "/" + playlistPage.batchTotal
                        color: Theme.primaryLight
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        font.bold: true
                    }
                }
            }
        }
    }

    // ── 批量下载进度条 ──
    Rectangle {
        id: batchProgressBar
        visible: playlistPage.batchDownloading
        x: 8
        y: infoCard.y + infoCard.height + 4
        width: parent.width - 16
        height: 22
        radius: 8
        color: Theme.bgSecondary
        border.color: Theme.redLine
        border.width: 1
        clip: true
        z: 10

        Rectangle {
            height: parent.height
            color: Theme.withAlpha(Theme.primary, 0.35)
            width: playlistPage.batchTotal > 0
                   ? ((playlistPage.batchDone + playlistPage.batchCurrentProgress) / playlistPage.batchTotal) * parent.width
                   : 0
        }
        Text {
            anchors.centerIn: parent
            width: parent.width - 12
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: "正在下载 " + playlistPage.batchDone + "/" + playlistPage.batchTotal
                  + "  " + Math.round(playlistPage.batchCurrentProgress * 100) + "%"
                  + (playlistPage.batchCurrentName ? "  " + playlistPage.batchCurrentName : "")
            color: Theme.textPrimary
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
        }
    }

    // ── 空/加载状态 ──
    Column {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 22
        spacing: 8
        visible: playlistPage.songs.length === 0

        Rectangle {
            width: 40
            height: 40
            radius: 20
            color: Theme.bgCard
            anchors.horizontalCenter: parent.horizontalCenter
            Text {
                anchors.centerIn: parent
                text: playlistPage.loading ? "…" : "♪"
                color: Theme.textTertiary
                font.pixelSize: Theme.fontLarge
                font.family: Theme.fontFamily
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: playlistPage.loading ? "正在加载歌单..." : "这个歌单还没有歌曲"
            color: Theme.textTertiary
            font.pixelSize: Theme.fontSmall
            font.family: Theme.fontFamily
        }
    }

    // ── 歌曲列表 ──
    ListView {
        id: songList
        anchors.top: infoCard.bottom
        anchors.topMargin: playlistPage.batchDownloading ? 30 : 6
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        clip: true
        cacheBuffer: 300
        visible: playlistPage.songs.length > 0
        model: playlistPage.songs
        spacing: 4

        header: Item { width: 1; height: 2 }
        footer: Item { width: 1; height: 8 }

        delegate: Rectangle {
            id: songItem
            x: 8
            width: songList.width - 16
            height: 40
            radius: 10
            color: songMouse.pressed ? Theme.bgCardHover : Theme.bgCard
            border.color: Theme.border
            border.width: 1

            Behavior on color { ColorAnimation { duration: 80 } }

            Row {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 8

                // 序号 / 封面
                Rectangle {
                    width: 28
                    height: 28
                    radius: 7
                    clip: true
                    color: Theme.bgTertiary
                    anchors.verticalCenter: parent.verticalCenter

                    Image {
                        anchors.fill: parent
                        source: modelData.cover || ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        sourceSize.width: 56
                        sourceSize.height: 56
                        visible: !!modelData.cover
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: !modelData.cover
                        text: index + 1
                        color: index < 3 ? Theme.primaryLight : Theme.textTertiary
                        font.pixelSize: Theme.fontSmall
                        font.family: Theme.fontFamily
                        font.bold: index < 3
                    }

                    // 已下载标记
                    Rectangle {
                        visible: modelData.downloaded === true
                        width: 9
                        height: 9
                        radius: 5
                        color: Theme.success
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.rightMargin: -1
                        anchors.bottomMargin: -1
                        border.color: Theme.bgCard
                        border.width: 1
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 28 - 8 - 26 - 8
                    spacing: 1

                    Text {
                        text: modelData.name || ""
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontSmall
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                        width: parent.width
                        maximumLineCount: 1
                    }
                    Text {
                        text: (modelData.artist || "未知歌手") + (modelData.album ? " · " + modelData.album : "")
                        color: Theme.textTertiary
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                        width: parent.width
                        maximumLineCount: 1
                    }
                }

                Rectangle {
                    width: 26
                    height: 26
                    radius: 13
                    anchors.verticalCenter: parent.verticalCenter
                    color: playBtnMouse.pressed ? Theme.primaryDark : Theme.withAlpha(Theme.primary, 0.9)

                    Text {
                        anchors.centerIn: parent
                        text: "▶"
                        color: "white"
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                    }
                    MouseArea {
                        id: playBtnMouse
                        anchors.fill: parent
                        anchors.margins: -3
                        onClicked: playlistPage.playSong(modelData, playlistPage.songs)
                    }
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

    function formatCount(n) {
        if (n >= 100000000) return (n / 100000000).toFixed(1) + "亿"
        if (n >= 10000) return (n / 10000).toFixed(1) + "万"
        return n
    }

    function load(id) {
        if (!id) return
        if (playlistPage.loading && playlistPage.playlistId === id) return
        playlistPage.playlistId = id
        playlistPage.loading = true
        playlistPage.songs = []
        playlistPage.coverImgUrl = ""
        playlistPage.playCount = 0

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
            }
        }, function(e) {
            playlistPage.batchDownloading = false
        })
    }

    function checkBatchStatus() {
        ApiClient.batchStatus(function(d) {
            if (d && d.code === 200 && d.status) {
                var s = d.status
                playlistPage.batchDone = s.done || 0
                playlistPage.batchFailed = s.failed || 0
                playlistPage.batchCurrentName = s.currentName || ""
                if (s.finished || s.cancelled || !s.running) {
                    playlistPage.batchDownloading = false
                    batchStatusTimer.stop()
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
