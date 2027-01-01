import QtQuick 2.12
import "../components"

// 播放页（黑胶 + 歌词 + 全宽底部控制栏）
Rectangle {
    id: playerPage
    objectName: "player"
    width: Theme.screenWidth
    height: Theme.screenHeight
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
        if (!hasSong) return false
        if (currentSong.downloaded === true) return true
        if (currentSong.localPath && currentSong.localPath !== "") return true
        if (pathResolver) {
            var p = pathResolver(currentSong)
            if (p !== undefined && p !== null && p !== "") return true
        }
        return false
    }

    function fmtTime(ms) {
        if (!ms || ms < 0) return "00:00"
        var total = Math.floor(ms / 1000)
        var m = Math.floor(total / 60)
        var s = total % 60
        return (m < 10 ? "0" + m : "" + m) + ":" + (s < 10 ? "0" + s : "" + s)
    }

    function fmtCount(n) {
        var v = Number(n || 0)
        if (v <= 0) return "评论"
        if (v >= 10000) {
            var s = (v / 10000).toFixed(1)
            if (s.charAt(s.length - 1) === "0") s = s.substring(0, s.length - 2)
            return s + "万"
        }
        return String(v)
    }

    onCurrentSongChanged: {
        disc.rotation = 0
        playerPage.dragPos = -1
    }

    // ── 背景：模糊封面 + 暗色渐变光效 ──
    Image {
        anchors.fill: parent
        visible: playerPage.hasSong && !!playerPage.currentSong.cover
        source: playerPage.hasSong && playerPage.currentSong.cover ? playerPage.currentSong.cover : ""
        sourceSize.width: 12
        sourceSize.height: 12
        fillMode: Image.Stretch
        smooth: true
        opacity: 0.45
    }
    Image {
        anchors.fill: parent
        source: Theme.bgSource(1)
        sourceSize.width: 320
        sourceSize.height: 170
        smooth: true
    }

    // ── 顶栏 ──
    Rectangle {
        x: 5; y: 2; width: 24; height: 20; radius: 10
        color: backMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: Theme.cBorder
        AppIcon { anchors.centerIn: parent; size: 12; name: "chevron-left"; color: Theme.cText }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: playerPage.backClicked()
        }
    }
    Text {
        x: 35; y: 8
        text: "NOW PLAYING"
        color: Theme.cOff
        font.pixelSize: 6
        font.letterSpacing: 1.5
        font.weight: Font.Medium
        font.family: Theme.fontFamily
    }

    // 评论入口
    Rectangle {
        x: 214; y: 2; width: 66; height: 20; radius: 10
        color: commentMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: Theme.cBorder
        Row {
            anchors.centerIn: parent
            spacing: 3
            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 10; name: "message"; color: Theme.cSub }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: playerPage.fmtCount(playerPage.commentCount)
                color: Theme.cText
                font.pixelSize: 9
                font.family: Theme.fontFamily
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
        x: 286; y: 2; width: 28; height: 20; radius: 10
        color: playerPage.liked ? Theme.cRedTint : Theme.cSurface
        border.width: 1
        border.color: playerPage.liked ? Theme.cRedLine : Theme.cBorder
        scale: likeMouse.pressed ? 0.9 : 1.0
        Behavior on scale { NumberAnimation { duration: 80 } }
        AppIcon {
            anchors.centerIn: parent; size: 12; name: "heart"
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
    Rectangle { x: 8; y: 26; width: 108; height: 108; radius: 54; color: "#1AE0453C" }
    Item {
        id: disc
        x: 14; y: 32; width: 96; height: 96

        Rectangle {
            anchors.fill: parent; radius: 48
            color: "#0C0E14"; border.width: 1; border.color: "#2E3342"
        }
        CoverArt {
            anchors.centerIn: parent
            width: 76; height: 76; circular: true; radius: 38
            source: playerPage.hasSong && playerPage.currentSong.cover ? playerPage.currentSong.cover : ""
            fallbackA: "#D8493F"; fallbackB: "#6E1414"
        }
        Rectangle { anchors.centerIn: parent; width: 92; height: 92; radius: 46; color: "transparent"; border.width: 1; border.color: "#18FFFFFF" }
        Rectangle { anchors.centerIn: parent; width: 86; height: 86; radius: 43; color: "transparent"; border.width: 1; border.color: "#10FFFFFF" }
        Rectangle {
            anchors.centerIn: parent
            width: 11; height: 11; radius: 5.5
            color: Theme.cBg; border.width: 2; border.color: "#3A3F4E"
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
        x: 106; y: 22
        Rectangle { width: 9; height: 9; radius: 4.5; color: "#2A2E3A"; border.width: 1; border.color: "#4A5062" }
        Item {
            id: tonearm
            x: 3; y: 3.5
            property real armAngle: playerPage.playing ? 28 : 6
            Behavior on armAngle { NumberAnimation { duration: 180 } }
            transform: Rotation { origin.x: 0; origin.y: 0; angle: tonearm.armAngle }
            Rectangle { width: 3; height: 46; radius: 1.5; color: "#B7BDCB" }
            Rectangle { y: 42; x: -3; width: 9; height: 12; radius: 2; color: "#D5DAE4" }
        }
    }

    // ── 歌曲信息 ──
    Text {
        x: 122; y: 28; width: 192
        text: playerPage.hasSong ? (playerPage.currentSong.name || "未知歌曲") : "还未开始播放"
        color: Theme.cBright
        font.pixelSize: 15
        font.weight: Font.DemiBold
        font.family: Theme.fontFamily
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Text {
        x: 122; y: 49; width: 192
        text: playerPage.hasSong
              ? ((playerPage.currentSong.artist || "未知歌手")
                 + (playerPage.currentSong.album ? " · " + playerPage.currentSong.album : ""))
              : "从歌单或搜索中选择歌曲"
        color: Theme.cSub
        font.pixelSize: 9
        font.family: Theme.fontFamily
        elide: Text.ElideRight
        maximumLineCount: 1
    }

    Row {
        x: 122; y: 63
        spacing: 4
        Rectangle {
            visible: playerPage.showSq
            width: 22; height: 12; radius: 3
            color: Theme.cGoldBg; border.width: 1; border.color: Theme.cGoldLine
            Text {
                anchors.centerIn: parent
                text: "SQ"
                color: Theme.cGold
                font.pixelSize: 6
                font.weight: Font.Medium
                font.family: Theme.fontFamily
            }
        }
        Rectangle {
            visible: playerPage.hasSong
            width: playerPage.cached ? 34 : 40
            height: 12; radius: 3
            color: playerPage.cached ? Theme.cGreenBg : Theme.cRedTint
            border.width: 1
            border.color: playerPage.cached ? Theme.cGreenLine : Theme.cRedLine
            Text {
                anchors.centerIn: parent
                text: playerPage.cached ? "已缓存" : "↓ 下载"
                color: playerPage.cached ? Theme.cGreen : Theme.cRedSoft
                font.pixelSize: 6
                font.family: Theme.fontFamily
            }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -2
                enabled: !playerPage.cached
                onClicked: if (playerPage.currentSong) playerPage.downloadRequested(playerPage.currentSong, true)
            }
        }
    }

    // ── 歌词（上一句 / 当前 / 下一句）──
    Text {
        x: 122; y: 80; width: 190
        visible: playerPage.hasLyrics && playerPage.prevLyric !== ""
        text: playerPage.prevLyric
        color: Theme.cOff
        opacity: 0.62
        font.pixelSize: 8
        font.family: Theme.fontFamily
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Text {
        x: 122; y: 92; width: 190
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
        font.pixelSize: playerPage.hasLyrics ? 12 : 10
        font.weight: playerPage.hasLyrics ? Font.DemiBold : Font.Normal
        font.family: Theme.fontFamily
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Text {
        x: 122; y: 110; width: 190
        visible: playerPage.hasLyrics && playerPage.nextLyric !== ""
        text: playerPage.nextLyric
        color: Theme.cSub
        font.pixelSize: 9
        font.family: Theme.fontFamily
        elide: Text.ElideRight
        maximumLineCount: 1
    }

    // ── 底部全宽控制栏 ──
    Rectangle {
        x: 0; y: 126; width: 320; height: 44
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#10121A" }
            GradientStop { position: 1.0; color: "#07080C" }
        }
        Rectangle { width: parent.width; height: 1; color: "#242834" }
    }

    // 进度条
    Rectangle {
        x: 16; y: 132; width: 288; height: 3; radius: 1.5
        color: "#2A2E3A"
    }
    Rectangle {
        x: 16; y: 132; width: 288 * playerPage.ratio; height: 3; radius: 1.5
        visible: playerPage.ratio > 0
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "#FF7A70" }
            GradientStop { position: 1.0; color: Theme.cRed }
        }
    }
    Rectangle {
        x: 16 + 288 * playerPage.ratio - 4
        y: 129.5
        width: 8; height: 8; radius: 4
        color: "#FFFFFF"; border.width: 2; border.color: Theme.cRed
        visible: playerPage.hasSong && playerPage.durationMs > 0
    }
    MouseArea {
        x: 8; y: 128; width: 304; height: 18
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
        x: 16; y: 138
        text: playerPage.fmtTime(playerPage.shownPos)
        color: Theme.cSub
        font.pixelSize: 7
        font.family: Theme.fontFamily
    }
    Text {
        x: 262; y: 138; width: 42
        horizontalAlignment: Text.AlignRight
        text: playerPage.fmtTime(playerPage.durationMs)
        color: Theme.cSub
        font.pixelSize: 7
        font.family: Theme.fontFamily
    }

    // 控制行：循环 / 上一首 / 播放 / 下一首 / 队列
    AppIcon {
        x: 22; y: 152; size: 16
        name: "repeat"
        color: playerPage.repeatAll ? Theme.cRedSoft : Theme.cSub
    }
    MouseArea {
        x: 15; y: 145; width: 30; height: 30
        onClicked: playerPage.repeatToggled()
    }

    AppIcon { x: 76; y: 149; size: 20; name: "skip-back"; color: Theme.cText }
    MouseArea {
        x: 68; y: 144; width: 36; height: 34
        onClicked: playerPage.prevClicked()
    }

    Rectangle {
        x: 131; y: 139; width: 58; height: 40; radius: 20
        color: "#22E0453C"
    }
    Rectangle {
        x: 135; y: 144; width: 50; height: 30; radius: 15
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#F25D53" }
            GradientStop { position: 1.0; color: "#C2332C" }
        }
        border.width: 1; border.color: "#66FF9A92"
        scale: playMouse.pressed ? 0.93 : 1.0
        Behavior on scale { NumberAnimation { duration: 80 } }
        AppIcon {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: playerPage.playing ? 0 : 1
            size: 13
            name: playerPage.playing ? "pause" : "play"
            color: "#FFFFFF"
            filled: true
        }
    }
    MouseArea {
        id: playMouse
        x: 128; y: 138; width: 64; height: 42
        onClicked: playerPage.playPauseClicked()
    }

    AppIcon { x: 224; y: 149; size: 20; name: "skip-forward"; color: Theme.cText }
    MouseArea {
        x: 216; y: 144; width: 36; height: 34
        onClicked: playerPage.nextClicked()
    }

    AppIcon { x: 282; y: 152; size: 16; name: "list"; color: Theme.cSub }
    MouseArea {
        x: 272; y: 144; width: 42; height: 34
        onClicked: playerPage.queueClicked()
    }
}
