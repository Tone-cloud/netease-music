import QtQuick 2.12
import "../components"
import "../components/Format.js" as Fmt

// 播放页：模糊封面底 + 黑胶唱片与唱臂 + 大字号歌词 + 全宽底部控制栏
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
    signal queueClicked()
    signal seekRequested(real ms)

    property var currentSong: null
    property var playlist: []
    property int currentIndex: -1
    property string playState: "idle"       // idle | loading | playing | paused | error
    property string statusMessage: ""
    property real positionMs: 0
    property real durationMs: 0
    property string prevLyric: ""
    property string currentLyric: ""
    property string nextLyric: ""
    property bool hasLyrics: false
    property bool liked: false
    property int commentCount: 0
    property bool repeatAll: false
    property bool isLoggedIn: false
    property int downloadTick: 0
    property bool downloadBusy: false
    property real downloadProgress: 0
    property var pathResolver: null
    property real dragPos: -1

    readonly property bool playing: playState === "playing"
    readonly property bool hasSong: currentSong !== null && currentSong !== undefined
    readonly property bool cached: computeCached()
    readonly property bool showSq: hasSong && (currentSong.sq === true || currentSong.hq === true)
    readonly property real shownPos: dragPos >= 0 ? dragPos : positionMs
    readonly property real ratio: durationMs > 0 ? Math.max(0, Math.min(1, shownPos / durationMs)) : 0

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

    onCurrentSongChanged: {
        disc.rotation = 0
        playerPage.dragPos = -1
    }

    // ── 背景：模糊封面 + 暗色渐变光效 ──
    Image {
        anchors.fill: parent
        visible: playerPage.hasSong && !!playerPage.currentSong.cover
        source: playerPage.hasSong && playerPage.currentSong.cover ? playerPage.currentSong.cover : ""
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

    // ── 顶栏 ──
    Rectangle {
        x: 8; y: 2; width: 28; height: 26; radius: 13
        color: backMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: Theme.cBorder
        AppIcon { anchors.centerIn: parent; size: 14; name: "chevron-left"; color: Theme.cText }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: playerPage.backClicked()
        }
    }
    Text {
        x: 44; y: 9
        text: "NOW PLAYING"
        color: Theme.cOff
        font.pixelSize: 8
        font.letterSpacing: 1.4
        font.weight: Font.Medium
        font.family: Theme.fontFamily
        renderType: Theme.textRender
    }

    // 评论入口
    Rectangle {
        x: 204; y: 2; width: 68; height: 26; radius: 13
        color: commentMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: Theme.cBorder
        Row {
            anchors.centerIn: parent
            spacing: 4
            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 12; name: "message"; color: Theme.cSub }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: playerPage.fmtCount(playerPage.commentCount)
                color: Theme.cText
                font.pixelSize: Theme.fsSub
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
        }
        MouseArea {
            id: commentMouse
            anchors.fill: parent
            anchors.margins: -1
            onClicked: playerPage.commentClicked()
        }
    }

    // 红心
    Rectangle {
        x: 282; y: 2; width: 28; height: 26; radius: 13
        color: playerPage.liked ? Theme.cRedTint : Theme.cSurface
        border.width: 1
        border.color: playerPage.liked ? Theme.cRedLine : Theme.cBorder
        scale: likeMouse.pressed ? 0.9 : 1.0
        Behavior on scale { NumberAnimation { duration: 80 } }
        AppIcon {
            anchors.centerIn: parent; size: 14; name: "heart"
            color: playerPage.liked ? Theme.cRed : Theme.cSub
            filled: playerPage.liked
        }
        MouseArea {
            id: likeMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: playerPage.likeClicked()
        }
    }

    // ── 黑胶唱片 ──
    Rectangle { x: 12; y: 30; width: 96; height: 96; radius: 48; color: "#1FE0453C" }
    Item {
        id: disc
        x: 18; y: 34; width: 84; height: 84

        Rectangle {
            anchors.fill: parent; radius: 42
            color: "#0C0E14"; border.width: 1; border.color: "#303546"
        }
        CoverArt {
            anchors.centerIn: parent
            width: 68; height: 68; circular: true; radius: 34
            source: playerPage.hasSong && playerPage.currentSong.cover ? playerPage.currentSong.cover : ""
            fallbackA: "#D8493F"; fallbackB: "#6E1414"
        }
        Rectangle { anchors.centerIn: parent; width: 81; height: 81; radius: 40.5; color: "transparent"; border.width: 1; border.color: "#1CFFFFFF" }
        Rectangle { anchors.centerIn: parent; width: 75; height: 75; radius: 37.5; color: "transparent"; border.width: 1; border.color: "#12FFFFFF" }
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
        x: 100; y: 22
        Rectangle { width: 9; height: 9; radius: 4.5; color: "#2A2E3A"; border.width: 1; border.color: "#4A5062" }
        Item {
            id: tonearm
            x: 3; y: 3.5
            property real armAngle: playerPage.playing ? 28 : 6
            Behavior on armAngle { NumberAnimation { duration: 180 } }
            transform: Rotation { origin.x: 0; origin.y: 0; angle: tonearm.armAngle }
            Rectangle { width: 3; height: 42; radius: 1.5; color: "#B7BDCB" }
            Rectangle { y: 38; x: -3; width: 9; height: 11; radius: 2; color: "#D5DAE4" }
        }
    }

    // ── 歌曲信息 ──
    Text {
        x: 122; y: 28; width: 190
        text: playerPage.hasSong ? (playerPage.currentSong.name || "未知歌曲") : "还未开始播放"
        color: Theme.cBright
        font.pixelSize: Theme.fsTitle
        font.weight: Font.DemiBold
        font.family: Theme.fontFamily
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Text {
        x: 122; y: 49; width: 190
        text: playerPage.hasSong
              ? ((playerPage.currentSong.artist || "未知歌手")
                 + (playerPage.currentSong.album ? " · " + playerPage.currentSong.album : ""))
              : "从歌单或搜索中选择歌曲"
        color: Theme.cSub
        font.pixelSize: Theme.fsSub
        font.family: Theme.fontFamily
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }

    Row {
        x: 122; y: 65
        spacing: 5
        Rectangle {
            visible: playerPage.showSq
            width: 24; height: 16; radius: 4
            color: Theme.cGoldBg; border.width: 1; border.color: Theme.cGoldLine
            Text {
                anchors.centerIn: parent
                text: "SQ"
                color: Theme.cGold
                font.pixelSize: 8
                font.weight: Font.Bold
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
        }
        Rectangle {
            visible: playerPage.hasSong
            width: playerPage.downloadBusy ? 64 : (playerPage.cached ? 48 : 50)
            height: 16; radius: 8
            color: playerPage.downloadBusy ? Theme.cRedTint
                   : (playerPage.cached ? Theme.cGreenBg : Theme.cRedTint)
            border.width: 1
            border.color: playerPage.downloadBusy ? Theme.cRedHi
                          : (playerPage.cached ? Theme.cGreenLine : Theme.cRedLine)
            Text {
                anchors.centerIn: parent
                text: playerPage.downloadBusy
                      ? ("下载中 " + Math.round(Math.max(0, Math.min(1, playerPage.downloadProgress)) * 100) + "%")
                      : (playerPage.cached ? "已缓存" : "↓ 下载")
                color: playerPage.downloadBusy ? Theme.cRedSoft
                       : (playerPage.cached ? Theme.cGreen : Theme.cRedSoft)
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -4
                enabled: !playerPage.cached && !playerPage.downloadBusy
                onClicked: if (playerPage.currentSong) playerPage.downloadRequested(playerPage.currentSong, true)
            }
        }
    }

    // ── 歌词（上一句 / 当前 / 下一句）──
    Text {
        x: 122; y: 85; width: 190
        visible: playerPage.hasLyrics && playerPage.prevLyric !== ""
        text: playerPage.prevLyric
        color: Theme.cOff
        opacity: 0.85
        font.pixelSize: Theme.fsCap
        font.family: Theme.fontFamily
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Text {
        x: 122; y: 96; width: 190
        text: {
            if (playerPage.playState === "error" && playerPage.statusMessage !== "")
                return playerPage.statusMessage
            if (playerPage.hasLyrics) return playerPage.currentLyric
            if (playerPage.playState === "idle" && playerPage.hasSong)
                return playerPage.cached ? "已下载，点击播放" : "未下载，下载后即可播放"
            return playerPage.statusMessage !== "" ? playerPage.statusMessage : "暂无歌词"
        }
        color: playerPage.playState === "error" ? Theme.error
               : (playerPage.hasLyrics ? Theme.cBright : (playerPage.hasSong ? Theme.cSub : Theme.cOff))
        font.pixelSize: playerPage.hasLyrics ? 12 : Theme.fsBody
        font.weight: playerPage.hasLyrics ? Font.DemiBold : Font.Normal
        font.family: Theme.fontFamily
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Text {
        x: 122; y: 111; width: 190
        visible: playerPage.hasLyrics && playerPage.nextLyric !== ""
        text: playerPage.nextLyric
        color: Theme.cSub
        font.pixelSize: Theme.fsCap
        font.family: Theme.fontFamily
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }

    // ── 底部全宽控制栏 ──
    Rectangle {
        x: 0; y: 122; width: 320; height: 48
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#131722" }
            GradientStop { position: 1.0; color: "#07090E" }
        }
        Rectangle { width: parent.width; height: 1; color: "#242A3A" }
    }

    // 进度条
    Rectangle {
        x: 16; y: 127; width: 288; height: 4; radius: 2
        color: "#2A3042"
    }
    Rectangle {
        x: 16; y: 127; width: 288 * playerPage.ratio; height: 4; radius: 2
        visible: playerPage.ratio > 0
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "#FF8A7F" }
            GradientStop { position: 1.0; color: Theme.cRed }
        }
    }
    Rectangle {
        x: 16 + 288 * playerPage.ratio - 5
        y: 124
        width: 10; height: 10; radius: 5
        color: "#FFFFFF"; border.width: 2; border.color: Theme.cRed
        visible: playerPage.hasSong && playerPage.durationMs > 0
    }
    MouseArea {
        x: 8; y: 121; width: 304; height: 22
        enabled: playerPage.durationMs > 0
        preventStealing: true
        function posFromX(mx) {
            var r = Math.max(0, Math.min(1, (mx - 8) / 288))
            return r * playerPage.durationMs
        }
        onPressed: playerPage.dragPos = posFromX(mouse.x)
        onPositionChanged: if (pressed) playerPage.dragPos = posFromX(mouse.x)
        onReleased: {
            var ms = playerPage.dragPos
            playerPage.dragPos = -1
            if (ms >= 0) playerPage.seekRequested(ms)
        }
        onCanceled: playerPage.dragPos = -1
    }

    Text {
        x: 16; y: 131
        text: playerPage.fmtTime(playerPage.shownPos)
        color: Theme.cSub
        font.pixelSize: Theme.fsCap
        font.family: Theme.fontFamily
        renderType: Theme.textRender
    }
    Text {
        x: 260; y: 131; width: 44
        horizontalAlignment: Text.AlignRight
        text: playerPage.fmtTime(playerPage.durationMs)
        color: Theme.cSub
        font.pixelSize: Theme.fsCap
        font.family: Theme.fontFamily
        renderType: Theme.textRender
    }

    // 循环
    AppIcon {
        x: 22; y: 150; size: 18
        name: "repeat"
        color: playerPage.repeatAll ? Theme.cRedSoft : Theme.cSub
    }
    MouseArea {
        x: 12; y: 143; width: 38; height: 26
        onClicked: playerPage.repeatToggled()
    }

    // 上一首
    AppIcon { x: 74; y: 148; size: 20; name: "skip-back"; color: Theme.cText }
    MouseArea {
        x: 66; y: 143; width: 36; height: 26
        onClicked: playerPage.prevClicked()
    }

    // 播放 / 暂停
    Rectangle {
        x: 133; y: 138; width: 56; height: 36; radius: 18
        color: "#22E0453C"
    }
    Rectangle {
        x: 136; y: 141; width: 50; height: 30; radius: 15
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#F25F55" }
            GradientStop { position: 1.0; color: "#C2332C" }
        }
        border.width: 1; border.color: "#66FF9A92"
        scale: playMouse.pressed ? 0.93 : 1.0
        Behavior on scale { NumberAnimation { duration: 80 } }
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
        x: 130; y: 137; width: 62; height: 36
        onClicked: playerPage.playPauseClicked()
    }

    // 下一首
    AppIcon { x: 226; y: 148; size: 20; name: "skip-forward"; color: Theme.cText }
    MouseArea {
        x: 218; y: 143; width: 36; height: 26
        onClicked: playerPage.nextClicked()
    }

    // 队列
    AppIcon { x: 282; y: 150; size: 18; name: "list"; color: Theme.cSub }
    MouseArea {
        x: 272; y: 143; width: 38; height: 26
        onClicked: playerPage.queueClicked()
    }
}
