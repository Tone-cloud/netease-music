import QtQuick 2.12
import "../components"
import "../components/Format.js" as Fmt

// 播放页：模糊封面底 + 黑胶唱片；内容区完整展示歌曲信息（歌名/歌手/专辑/时长/音质/下载状态 + 当前歌词）；
// 移除进度条与拖动，底部仅保留播放控制栏（循环 / 上一首 / 播放暂停 / 下一首 / 队列）。
Rectangle {
    id: playerPage
    objectName: "player"
    width: 320
    height: 170
    color: Theme.cBg
    clip: true

    signal backClicked()
    signal prevClicked()
    signal nextClicked()
    signal playPauseClicked()
    signal commentClicked()
    signal likeClicked()
    signal repeatToggled()
    signal downloadRequested(var song, bool withLyrics)
    signal upgradeRequested(var song)
    signal downloadPauseToggled()
    signal queueClicked()

    property var currentSong: null
    property var playlist: []
    property int currentIndex: -1
    property string playState: "idle"       // idle | loading | playing | paused | error
    property string statusMessage: ""
    property real durationMs: 0
    property string prevLyric: ""
    property string currentLyric: ""
    property string nextLyric: ""
    property string lyricTrans: ""
    property bool hasLyrics: false
    property bool lyricActive: true       // false=开场前（歌词尚未到第一句时间）
    property bool lyricLoading: false
    property bool liked: false
    property int commentCount: 0
    property bool repeatAll: false
    property bool isLoggedIn: false
    property int downloadTick: 0
    property bool downloadBusy: false
    property real downloadProgress: 0
    property real downloadSpeed: 0
    property bool downloadPaused: false
    property string downloadedLevel: ""
    property var pathResolver: null

    readonly property bool playing: playState === "playing"
    readonly property bool hasSong: currentSong !== null && currentSong !== undefined
    readonly property bool cached: computeCached()
    readonly property string levelShort: cached ? Fmt.levelShort(downloadedLevel) : ""
    readonly property bool showSq: hasSong && (currentSong.sq === true || currentSong.hq === true)
    readonly property string songTitle: hasSong ? (currentSong.name || "未知歌曲") : "还未开始播放"
    // 播放页背景：远程封面走 image://netease 缩略图（复用线程池下载与磁盘缓存，避免整张原图二次下载）
    readonly property string coverBgSource: {
        if (!hasSong || !currentSong.cover) return ""
        var c = String(currentSong.cover)
        if (c.indexOf("http://") === 0 || c.indexOf("https://") === 0)
            return "image://netease/32/p/" + encodeURIComponent(c)
        return c
    }
    readonly property string songArtistLine: {
        if (!hasSong) return "从歌单或搜索中选择歌曲"
        var s = currentSong.artist || "未知歌手"
        if (currentSong.album) s += " · " + currentSong.album
        return s
    }

    function computeCached() {
        var tick = downloadTick
        if (tick < 0) return false
        if (!hasSong) return false
        if (currentSong.downloaded === true) return true
        if (currentSong.localPath && currentSong.localPath !== "") return true
        if (pathResolver) {
            var p = pathResolver(currentSong)
            if (p !== undefined && p !== null && p !== "") return true
        }
        return false
    }

    function fmtTime(ms) { return Fmt.clock(ms) }
    function fmtCount(n) { return Fmt.count(n, "评论") }

    onCurrentSongChanged: disc.rotation = 0

    // ── 背景：封面暗化 + 渐变光效 ──
    Image {
        anchors.fill: parent
        visible: playerPage.coverBgSource !== ""
        source: playerPage.coverBgSource
        sourceSize.width: 16
        sourceSize.height: 16
        fillMode: Image.Stretch
        smooth: true
        opacity: 0.42
    }
    Image {
        anchors.fill: parent
        source: Theme.bgSource(1)
        sourceSize.width: 320
        sourceSize.height: 170
        smooth: false
    }

    // ── 顶栏（28px，Bili 紧凑规格）──
    Rectangle {
        x: 4; y: 2; width: 30; height: 24; radius: 12
        color: backMouse.pressed ? Theme.withAlpha(Theme.primary, 0.20) : Theme.bgSecondary
        border.width: 1
        border.color: backMouse.pressed ? Theme.primary : Theme.border
        scale: backMouse.pressed ? 0.93 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        AppIcon { anchors.centerIn: parent; size: 14; name: "chevron-left"; color: Theme.cText }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            anchors.margins: -4
            onClicked: playerPage.backClicked()
        }
    }
    Text {
        x: 42; y: 2; height: 24
        verticalAlignment: Text.AlignVCenter
        text: "正在播放"
        color: Theme.cText
        font.pixelSize: Theme.fsBody
        font.weight: Font.Medium
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
    }

    // 评论入口
    Rectangle {
        x: 222; y: 2; width: 60; height: 24; radius: 12
        color: commentMouse.pressed ? Theme.withAlpha(Theme.primary, 0.20) : Theme.bgSecondary
        border.width: 1
        border.color: commentMouse.pressed ? Theme.primary : Theme.border
        Row {
            anchors.centerIn: parent
            spacing: 3
            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 11; name: "message"; color: Theme.cSub }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: playerPage.fmtCount(playerPage.commentCount)
                color: Theme.cText
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
        }
        MouseArea {
            id: commentMouse
            anchors.fill: parent
            anchors.margins: -4
            onClicked: playerPage.commentClicked()
        }
    }

    // 红心
    Rectangle {
        x: 286; y: 2; width: 28; height: 24; radius: 12
        color: playerPage.liked ? Theme.cRedTint : Theme.bgSecondary
        border.width: 1
        border.color: playerPage.liked ? Theme.cRedLine : Theme.border
        scale: likeMouse.pressed ? 0.9 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.animFast } }
        AppIcon {
            anchors.centerIn: parent; size: 14; name: "heart"
            color: playerPage.liked ? Theme.cRed : Theme.cSub
            filled: playerPage.liked
        }
        MouseArea {
            id: likeMouse
            anchors.fill: parent
            anchors.margins: -4
            onClicked: playerPage.likeClicked()
        }
    }

    // ── 黑胶唱片 ──
    Rectangle { x: 8; y: 30; width: 88; height: 88; radius: 44; color: "#1FE0453C" }
    Item {
        id: disc
        x: 14; y: 36; width: 76; height: 76

        Rectangle {
            anchors.fill: parent; radius: 38
            color: "#0C0E14"; border.width: 1; border.color: "#303546"
        }
        CoverArt {
            anchors.centerIn: parent
            width: 62; height: 62; circular: true; radius: 31
            source: playerPage.hasSong && playerPage.currentSong.cover ? playerPage.currentSong.cover : ""
            active: playerPage.visible
            showPlaceholder: false
            fallbackA: "#D8493F"; fallbackB: "#6E1414"
        }
        Rectangle { anchors.centerIn: parent; width: 73; height: 73; radius: 36.5; color: "transparent"; border.width: 1; border.color: "#1CFFFFFF" }
        Rectangle { anchors.centerIn: parent; width: 67; height: 67; radius: 33.5; color: "transparent"; border.width: 1; border.color: "#12FFFFFF" }
        Rectangle {
            anchors.centerIn: parent
            width: 10; height: 10; radius: 5
            color: Theme.cBg; border.width: 2; border.color: "#3E4456"
        }

        RotationAnimation on rotation {
            running: playerPage.playing
            loops: Animation.Infinite
            from: 0
            to: 360
            duration: 20000
            easing.type: Easing.Linear
        }
    }

    // 唱臂
    Item {
        x: 90; y: 26
        Rectangle { width: 8; height: 8; radius: 4; color: "#2A2E3A"; border.width: 1; border.color: "#4A5062" }
        Item {
            id: tonearm
            x: 2.5; y: 3
            property real armAngle: playerPage.playing ? 28 : 6
            Behavior on armAngle { NumberAnimation { duration: 180 } }
            transform: Rotation { origin.x: 0; origin.y: 0; angle: tonearm.armAngle }
            Rectangle { width: 3; height: 38; radius: 1.5; color: "#B7BDCB" }
            Rectangle { y: 34; x: -3; width: 9; height: 10; radius: 2; color: "#D5DAE4" }
        }
    }

    // ── 歌曲信息（完整展示，不提前截断）──
    Column {
        x: 100; y: 32
        width: playerPage.width - 100 - 8
        spacing: 2

        Text {
            width: parent.width
            text: playerPage.songTitle
            color: playerPage.hasSong ? Theme.cBright : Theme.cSub
            font.pixelSize: playerPage.songTitle.length > 16 ? Theme.fsHead : Theme.fsTitle
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
            wrapMode: Text.Wrap
            lineHeight: 1.08
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: playerPage.songArtistLine
            color: Theme.cSub
            font.pixelSize: Theme.fsSub
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
            wrapMode: Text.Wrap
            lineHeight: 1.12
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        // 时长 · 音质 · 下载状态
        Row {
            spacing: 5

            Row {
                spacing: 2
                anchors.verticalCenter: parent.verticalCenter
                AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 10; name: "clock"; color: Theme.cOff
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: playerPage.hasSong && playerPage.durationMs > 0
                          ? playerPage.fmtTime(playerPage.durationMs) : "--:--"
                    color: Theme.cSub
                    font.pixelSize: Theme.fsCap
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }

            Rectangle {
                visible: playerPage.showSq
                anchors.verticalCenter: parent.verticalCenter
                width: 24; height: 16; radius: 4
                color: Theme.cGoldBg; border.width: 1; border.color: Theme.cGoldLine
                Text {
                    anchors.centerIn: parent
                    text: "SQ"
                    color: Theme.cGold
                    font.pixelSize: Theme.fsMini
                    font.weight: Font.Bold
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }

            // 下载 / 已下载（显示音质）/ 下载中（实时网速 + 暂停）
            Rectangle {
                visible: playerPage.hasSong
                anchors.verticalCenter: parent.verticalCenter
                width: dlRow.width + 12
                height: 16; radius: 8
                color: playerPage.downloadBusy ? Theme.cRedTint
                       : (playerPage.cached ? Theme.cGreenBg : Theme.cRedTint)
                border.width: 1
                border.color: playerPage.downloadBusy ? Theme.cRedHi
                              : (playerPage.cached ? Theme.cGreenLine : Theme.cRedLine)
                Row {
                    id: dlRow
                    anchors.centerIn: parent
                    spacing: 3
                    AppIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 9
                        name: playerPage.downloadBusy
                              ? (playerPage.downloadPaused ? "play" : "pause")
                              : (playerPage.cached ? "download-check" : "download")
                        color: playerPage.downloadBusy ? Theme.cRedSoft
                               : (playerPage.cached ? Theme.cGreen : Theme.cRedSoft)
                        filled: playerPage.downloadBusy
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: playerPage.downloadBusy
                              ? ((playerPage.downloadPaused ? "已暂停 " : "下载中 ")
                                 + Math.round(Math.max(0, Math.min(1, playerPage.downloadProgress)) * 100) + "%"
                                 + (!playerPage.downloadPaused && playerPage.downloadSpeed > 0
                                    ? " · " + Fmt.speed(playerPage.downloadSpeed) : ""))
                              : (playerPage.cached
                                 ? ("已下载" + (playerPage.levelShort !== "" ? " · " + playerPage.levelShort : ""))
                                 : "下载")
                        color: playerPage.downloadBusy ? Theme.cRedSoft
                               : (playerPage.cached ? Theme.cGreen : Theme.cRedSoft)
                        font.pixelSize: Theme.fsCap
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -5
                    onClicked: {
                        if (!playerPage.currentSong) return
                        if (playerPage.downloadBusy) playerPage.downloadPauseToggled()
                        else if (playerPage.cached) playerPage.upgradeRequested(playerPage.currentSong)
                        else playerPage.downloadRequested(playerPage.currentSong, true)
                    }
                }
            }
        }
    }

    // ── 当前歌词 / 播放状态（单行，底部信息条）──
    // · 有歌词：居中单行显示当前句，切换时轻微淡入；开场前显示首句但置灰（未高亮），避免误以为歌词不同步
    // · 长句自动缩小字号（12 / 11 / 10px），尽量完整显示
    Text {
        id: lyricLabel
        x: 12; y: 112
        width: playerPage.width - 24
        height: 15
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        text: {
            if (playerPage.playState === "error" && playerPage.statusMessage !== "")
                return playerPage.statusMessage
            if (playerPage.hasLyrics) return playerPage.currentLyric
            if (playerPage.lyricLoading && (playerPage.playState === "playing" || playerPage.playState === "loading"))
                return "歌词加载中…"
            if (playerPage.playState === "idle" && playerPage.hasSong)
                return playerPage.cached ? "已下载，点击播放" : "未下载，下载后即可播放"
            return playerPage.statusMessage !== "" ? playerPage.statusMessage : "暂无歌词"
        }
        readonly property bool lyricMode: playerPage.hasLyrics && playerPage.playState !== "error"
        readonly property bool activeLine: lyricMode && playerPage.lyricActive
        color: !lyricMode
               ? (playerPage.playState === "error" ? Theme.error
                  : (playerPage.hasSong ? Theme.cSub : Theme.cOff))
               : (activeLine ? Theme.cBright : Theme.cSub)
        font.pixelSize: lyricMode
                        ? (text.length > 30 ? 10 : (text.length > 23 ? 11 : 12))
                        : Theme.fsSub
        font.weight: activeLine ? Font.DemiBold : Font.Normal
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
        opacity: 1.0

        Connections {
            target: playerPage
            function onCurrentLyricChanged() { lyricFade.restart() }
        }
        SequentialAnimation {
            id: lyricFade
            NumberAnimation {
                target: lyricLabel
                property: "opacity"
                from: 0.35
                to: 1.0
                duration: 160
                easing.type: Easing.OutQuad
            }
        }
    }

    // ── 底部控制栏（无进度条）──
    Rectangle {
        x: 0; y: 130; width: 320; height: 40
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#12141B" }
            GradientStop { position: 1.0; color: "#08090D" }
        }
        Rectangle { width: parent.width; height: 1; color: Theme.withAlpha(Theme.cBorder, 0.7) }
    }

    // 循环
    AppIcon {
        x: 19; y: 141; size: 18
        name: "repeat"
        color: playerPage.repeatAll ? Theme.cRedSoft : Theme.cSub
    }
    MouseArea {
        x: 10; y: 134; width: 36; height: 32
        onClicked: playerPage.repeatToggled()
    }

    // 上一首
    AppIcon { x: 72; y: 140; size: 20; name: "skip-back"; color: Theme.cText }
    MouseArea {
        x: 64; y: 134; width: 36; height: 32
        onClicked: playerPage.prevClicked()
    }

    // 播放 / 暂停
    Rectangle {
        x: 134; y: 130; width: 52; height: 40; radius: 20
        color: "#22E0453C"
    }
    Rectangle {
        x: 137; y: 133; width: 46; height: 34; radius: 17
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#F25F55" }
            GradientStop { position: 1.0; color: "#C2332C" }
        }
        border.width: 1; border.color: "#66FF9A92"
        scale: playMouse.pressed ? 0.93 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        AppIcon {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: playerPage.playing ? 0 : 1
            size: 14
            name: playerPage.playing ? "pause" : "play"
            color: "#FFFFFF"
            filled: true
        }
    }
    MouseArea {
        id: playMouse
        x: 132; y: 130; width: 56; height: 40
        onClicked: playerPage.playPauseClicked()
    }

    // 下一首
    AppIcon { x: 228; y: 140; size: 20; name: "skip-forward"; color: Theme.cText }
    MouseArea {
        x: 220; y: 134; width: 36; height: 32
        onClicked: playerPage.nextClicked()
    }

    // 队列
    AppIcon { x: 283; y: 141; size: 18; name: "list"; color: Theme.cSub }
    MouseArea {
        x: 274; y: 134; width: 36; height: 32
        onClicked: playerPage.queueClicked()
    }
}
