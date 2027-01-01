import QtQuick 2.12
import "../components"
import "../components/Format.js" as Fmt

// 播放页 v3.6：唱片 + 歌曲信息 + 可滚动歌词 + 进度条（可拖动） + 系统风格控制栏 + 定时关机入口。
// · 歌词：多行滚动视口，当前句居中高亮（14px 加粗）+ 翻译，前后句灰色上下文（12px）；
//   可上下拖动浏览，松手 2.6s 后自动回到当前句；点击任意一句歌词可跳到该句时间点。
// · 进度：内嵌 FFmpeg 引擎约 250ms 上报真实进度；按住进度条拖动预览时间，松手才真正 seek。
// · 控制：上一首 / 播放暂停（红色圆钮）/ 下一首沿用系统播放页样式，左右为循环、队列与定时关机。
// · 顶部：返回 / 状态 / 定时关机 / 下载·音质胶囊 / 评论 / 喜欢。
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
    signal timerClicked()
    signal downloadRequested(var song, bool withLyrics)
    signal upgradeRequested(var song)
    signal downloadPauseToggled()
    signal queueClicked()
    signal seekRequested(real ms)

    property var currentSong: null
    property var playlist: []
    property int currentIndex: -1
    property string playState: "idle"       // idle | loading | playing | paused | error
    property string statusMessage: ""
    property real durationMs: 0
    property real positionMs: 0
    // 歌词（完整行列表 + 当前下标）；旧的前后句属性保留兼容（预览 / 回退渲染用）
    property var lyricLines: []
    property int lyricIndex: -1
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

    // 定时关机状态（由 main.qml 注入）
    property bool timerActive: false
    property string timerText: ""

    // 进度拖动
    property bool seekDragging: false
    property real seekRatio: 0

    readonly property bool playing: playState === "playing"
    readonly property bool hasSong: currentSong !== null && currentSong !== undefined
    readonly property bool isLocalSong: hasSong && (currentSong.isLocal === true
                                                    || String(currentSong.id || "").indexOf("local:") === 0)
    readonly property bool canSeek: hasSong && (playState === "playing" || playState === "paused")
    readonly property bool cached: computeCached()
    readonly property string levelShort: cached ? Fmt.levelShort(downloadedLevel) : ""
    readonly property bool showSq: hasSong && (currentSong.sq === true || currentSong.hq === true)
    readonly property string songTitle: hasSong ? (currentSong.name || "未知歌曲") : "还未开始播放"
    readonly property string stateLabel: {
        if (playState === "playing") return "正在播放"
        if (playState === "loading") return "加载中…"
        if (playState === "paused") return "已暂停"
        if (playState === "error") return "播放出错"
        return hasSong ? "未播放" : "正在播放"
    }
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
    // 歌词渲染数据：优先完整行列表；仅传前后句时合成 1~3 行
    readonly property var displayLines: {
        if (lyricLines && lyricLines.length > 0) return lyricLines
        var arr = []
        if (prevLyric) arr.push({ time: -2, text: prevLyric, trans: "" })
        if (currentLyric) arr.push({ time: -2, text: currentLyric, trans: lyricTrans || "" })
        if (nextLyric) arr.push({ time: -2, text: nextLyric, trans: "" })
        return arr
    }
    readonly property int effectiveIndex: {
        var n = displayLines ? displayLines.length : 0
        if (n <= 0) return -1
        var raw = 0
        if (lyricLines && lyricLines.length > 0) raw = lyricIndex >= 0 ? lyricIndex : 0
        else if (currentLyric) raw = prevLyric ? 1 : 0
        return Math.max(0, Math.min(n - 1, raw))
    }
    readonly property bool lyricStarted: (lyricLines && lyricLines.length > 0) ? lyricActive : true
    readonly property bool lyricError: playState === "error" && statusMessage !== ""
    readonly property string placeholderText: {
        if (lyricError) return statusMessage
        if (hasLyrics && displayLines.length > 0) return ""
        if (lyricLoading && (playState === "playing" || playState === "loading")) return "歌词加载中…"
        if (playState === "idle" && hasSong)
            return cached ? "已下载，点击播放" : "未下载，下载后即可播放"
        return statusMessage !== "" ? statusMessage : "暂无歌词"
    }
    readonly property real progress: durationMs > 0
                                       ? (seekDragging ? seekRatio
                                                       : Math.max(0, Math.min(1, positionMs / durationMs)))
                                       : 0
    readonly property real displayPosition: (seekDragging && durationMs > 0)
                                            ? seekRatio * durationMs : Math.max(0, positionMs)
    readonly property string downloadPillText: {
        if (isLocalSong) return "本地音乐"
        if (downloadBusy) {
            var pct = Math.round(Math.max(0, Math.min(1, downloadProgress)) * 100)
            if (downloadPaused) return "已暂停 " + pct + "%"
            return pct + "%" + (downloadSpeed > 0 ? " · " + Fmt.speed(downloadSpeed) : "")
        }
        if (cached) return "已下载" + (levelShort !== "" ? " · " + levelShort : "")
        return "下载"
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

    // 把当前歌词句滚动到视口中间（animated=true 时用缓动动画）
    function centerLyric(animated) {
        if (lyricList.count <= 0) return
        var idx = playerPage.effectiveIndex
        if (idx < 0) return
        var maxY = Math.max(0, lyricList.contentHeight - lyricList.height)
        var it = lyricList.itemAtIndex(idx)
        var target
        if (it) {
            target = it.y + it.height / 2 - lyricList.height / 2
        } else {
            lyricList.positionViewAtIndex(idx, ListView.Center)
            target = lyricList.contentY
        }
        target = Math.max(0, Math.min(maxY, target))
        if (!animated) {
            lyricScrollAnim.stop()
            lyricList.contentY = target
            return
        }
        if (Math.abs(lyricList.contentY - target) < 0.5) return
        lyricScrollAnim.stop()
        lyricScrollAnim.from = lyricList.contentY
        lyricScrollAnim.to = target
        lyricScrollAnim.duration = Math.min(280, Math.max(140, Math.abs(target - lyricList.contentY) * 2.1))
        lyricScrollAnim.start()
    }

    onCurrentSongChanged: {
        lyricBrowsing = false
        lyricResumeTimer.stop()
    }
    onVisibleChanged: {
        if (visible) {
            // 唱片轻微入场
            discWrap.scale = 0.86
            discWrap.opacity = 0.3
            discEnter.restart()
            Qt.callLater(function() { playerPage.centerLyric(false) })
        } else {
            discEnter.stop()
        }
    }

    Connections {
        target: playerPage
        function onEffectiveIndexChanged() {
            if (lyricBrowsing || !playerPage.visible) return
            Qt.callLater(function() { playerPage.centerLyric(true) })
        }
        function onDisplayLinesChanged() {
            lyricBrowsing = false
            lyricResumeTimer.stop()
            Qt.callLater(function() { playerPage.centerLyric(false) })
        }
    }

    property bool lyricBrowsing: false
    Timer {
        id: lyricResumeTimer
        interval: 2600
        repeat: false
        onTriggered: {
            playerPage.lyricBrowsing = false
            playerPage.centerLyric(true)
        }
    }
    NumberAnimation {
        id: lyricScrollAnim
        target: lyricList
        property: "contentY"
        duration: 220
        easing.type: Easing.OutCubic
    }
    ParallelAnimation {
        id: discEnter
        NumberAnimation {
            target: discWrap; property: "scale"
            from: 0.86; to: 1.0
            duration: 260; easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: discWrap; property: "opacity"
            from: 0.3; to: 1.0
            duration: 200; easing.type: Easing.OutQuad
        }
    }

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

    // ── 顶栏（22px）：返回 / 状态 / 定时关机 / 下载·音质 / 评论 / 喜欢 ──
    Rectangle {
        x: 4; y: 1; width: 28; height: 22; radius: 11
        color: backMouse.pressed ? Theme.withAlpha(Theme.primary, 0.20) : Theme.bgSecondary
        border.width: 1
        border.color: backMouse.pressed ? Theme.primary : Theme.border
        scale: backMouse.pressed ? 0.94 : 1.0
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
        x: 38; y: 1; width: 48; height: 22
        verticalAlignment: Text.AlignVCenter
        text: playerPage.stateLabel
        color: playerPage.playState === "error" ? Theme.error
               : (playerPage.playing ? Theme.cText : Theme.cSub)
        font.pixelSize: Theme.fsBody
        font.weight: Font.Medium
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }

    // 定时关机入口（已开启时高亮 + 红点提示）
    Rectangle {
        id: timerBtn
        x: 90; y: 1; width: 24; height: 22; radius: 11
        color: playerPage.timerActive ? Theme.cRedTint
               : (timerMouse.pressed ? Theme.withAlpha(Theme.primary, 0.20) : Theme.bgSecondary)
        border.width: 1
        border.color: playerPage.timerActive ? Theme.cRedLine
                      : (timerMouse.pressed ? Theme.primary : Theme.border)
        scale: timerMouse.pressed ? 0.92 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        AppIcon {
            anchors.centerIn: parent
            size: 13
            name: "clock-3"
            color: playerPage.timerActive ? Theme.cRedSoft : Theme.cSub
        }
        Rectangle {
            visible: playerPage.timerActive
            x: 17; y: 1; width: 5; height: 5; radius: 2.5
            color: Theme.cRedHi
            border.width: 1
            border.color: Theme.bgSecondary
        }
        MouseArea {
            id: timerMouse
            anchors.fill: parent
            anchors.margins: -5
            onClicked: playerPage.timerClicked()
        }
    }

    // 喜欢
    Rectangle {
        id: likeBtn
        x: 290; y: 1; width: 26; height: 22; radius: 11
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

    // 评论入口
    Rectangle {
        id: commentPill
        anchors.right: likeBtn.left
        anchors.rightMargin: 5
        y: 1; height: 22; radius: 11
        width: commentRow.width + 16
        color: commentMouse.pressed ? Theme.withAlpha(Theme.primary, 0.20) : Theme.bgSecondary
        border.width: 1
        border.color: commentMouse.pressed ? Theme.primary : Theme.border
        Row {
            id: commentRow
            anchors.centerIn: parent
            spacing: 3
            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 11; name: "message"; color: Theme.cSub }
            Text {
                id: commentText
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

    // 下载 / 已下载（音质）/ 下载中（进度 + 网速 + 暂停）
    Rectangle {
        id: dlPill
        visible: playerPage.hasSong
        anchors.right: commentPill.left
        anchors.rightMargin: 5
        y: 1; height: 22; radius: 11
        width: dlRow.width + 14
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
                name: playerPage.isLocalSong ? "folder-open"
                      : (playerPage.downloadBusy
                         ? (playerPage.downloadPaused ? "play" : "pause")
                         : (playerPage.cached ? "download-check" : "download"))
                color: playerPage.downloadBusy ? Theme.cRedSoft
                       : (playerPage.cached ? Theme.cGreen : Theme.cRedSoft)
                filled: playerPage.downloadBusy
            }
            Text {
                id: dlText
                anchors.verticalCenter: parent.verticalCenter
                // 为左侧状态与定时按钮留出空间，长文本省略
                width: Math.min(implicitWidth, 70)
                text: playerPage.downloadPillText
                color: playerPage.downloadBusy ? Theme.cRedSoft
                       : (playerPage.cached ? Theme.cGreen : Theme.cRedSoft)
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
        MouseArea {
            anchors.fill: parent
            anchors.margins: -4
            onClicked: {
                if (!playerPage.currentSong) return
                if (playerPage.downloadBusy) playerPage.downloadPauseToggled()
                else if (playerPage.cached) playerPage.upgradeRequested(playerPage.currentSong)
                else playerPage.downloadRequested(playerPage.currentSong, true)
            }
        }
    }

    // ── 黑胶唱片（64px，轻微入场动画）──
    Rectangle { x: 4; y: 39; width: 72; height: 72; radius: 36; color: "#1FE0453C" }
    Item {
        id: discWrap
        x: 8; y: 43; width: 64; height: 64
        Item {
            id: disc
            anchors.fill: parent
            Rectangle {
                anchors.fill: parent; radius: 32
                color: "#0C0E14"; border.width: 1; border.color: "#303546"
            }
            CoverArt {
                anchors.centerIn: parent
                width: 52; height: 52; circular: true; radius: 26
                source: playerPage.hasSong && playerPage.currentSong.cover ? playerPage.currentSong.cover : ""
                active: playerPage.visible
                showPlaceholder: false
                fallbackA: "#D8493F"; fallbackB: "#6E1414"
            }
            Rectangle { anchors.centerIn: parent; width: 60; height: 60; radius: 30; color: "transparent"; border.width: 1; border.color: "#1CFFFFFF" }
            Rectangle { anchors.centerIn: parent; width: 55; height: 55; radius: 27.5; color: "transparent"; border.width: 1; border.color: "#12FFFFFF" }
            Rectangle {
                anchors.centerIn: parent
                width: 8; height: 8; radius: 4
                color: Theme.cBg; border.width: 2; border.color: "#3E4456"
            }
            RotationAnimation on rotation {
                running: playerPage.visible && playerPage.playing
                loops: Animation.Infinite
                from: 0
                to: 360
                duration: 20000
                easing.type: Easing.Linear
            }
        }
    }

    // 唱臂（贴在唱片右上，收起/播放两档角度）
    Item {
        x: 60; y: 27; width: 22; height: 40
        Rectangle { width: 8; height: 8; radius: 4; color: "#2A2E3A"; border.width: 1; border.color: "#4A5062" }
        Item {
            id: tonearm
            x: 2.5; y: 3
            property real armAngle: playerPage.playing ? 26 : 4
            Behavior on armAngle { NumberAnimation { duration: 180 } }
            transform: Rotation { origin.x: 1.5; origin.y: 0; angle: tonearm.armAngle }
            Rectangle { width: 3; height: 32; radius: 1.5; color: "#B7BDCB" }
            Rectangle { y: 28; x: -3; width: 9; height: 9; radius: 2; color: "#D5DAE4" }
        }
    }

    // ── 歌曲信息 ──
    Text {
        x: 80; y: 21
        width: 236; height: 17
        verticalAlignment: Text.AlignVCenter
        text: playerPage.songTitle
        color: playerPage.hasSong ? Theme.cBright : Theme.cSub
        font.pixelSize: text.length > 15 ? 13 : 15
        font.weight: Font.DemiBold
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Text {
        x: 80; y: 38
        width: 236 - (playerPage.showSq ? 26 : 0)
        height: 12
        verticalAlignment: Text.AlignVCenter
        text: playerPage.songArtistLine
        color: Theme.cSub
        font.pixelSize: Theme.fsSub
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Rectangle {
        visible: playerPage.showSq
        x: 294; y: 38; width: 22; height: 13; radius: 4
        color: Theme.cGoldBg; border.width: 1; border.color: Theme.cGoldLine
        Text {
            anchors.centerIn: parent
            text: "SQ"
            color: Theme.cGold
            font.pixelSize: 8
            font.weight: Font.Bold
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
    }

    // ── 滚动歌词视口（加大字号，当前句 14px 加粗 + 翻译，上下文 12px）──
    ListView {
        id: lyricList
        x: 80; y: 50
        width: 236; height: 69
        clip: true
        model: playerPage.displayLines
        spacing: 0
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2800
        maximumFlickVelocity: 1600
        cacheBuffer: 220
        header: Item { width: 1; height: 18 }
        footer: Item { width: 1; height: 18 }
        visible: playerPage.placeholderText === ""

        onMovementStarted: {
            playerPage.lyricBrowsing = true
            lyricResumeTimer.stop()
            lyricScrollAnim.stop()
        }
        onMovementEnded: if (!moving && !flicking) lyricResumeTimer.restart()
        onFlickStarted: {
            playerPage.lyricBrowsing = true
            lyricResumeTimer.stop()
            lyricScrollAnim.stop()
        }
        onFlickEnded: if (!moving && !flicking) lyricResumeTimer.restart()
        onCountChanged: Qt.callLater(function() { if (!playerPage.lyricBrowsing) playerPage.centerLyric(false) })

        delegate: Item {
            id: lineItem
            width: lyricList.width
            readonly property bool current: index === playerPage.effectiveIndex
            readonly property int textLen: String(modelData.text || "").length
            readonly property int mainSize: current ? (textLen > 34 ? 13 : 14)
                                                    : (textLen > 36 ? 11 : 12)
            height: lineColumn.height + 4

            Column {
                id: lineColumn
                y: 2
                width: parent.width
                spacing: 2
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData.text || ""
                    color: lineItem.current
                           ? (playerPage.lyricStarted ? Theme.cBright : Theme.cSub)
                           : Theme.cOff
                    font.pixelSize: lineItem.mainSize
                    font.weight: lineItem.current
                                ? (playerPage.lyricStarted ? Font.DemiBold : Font.Medium)
                                : Font.Normal
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    lineHeight: 1.15
                }
                Text {
                    visible: lineItem.current && !!modelData.trans && modelData.trans !== ""
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData.trans || ""
                    color: Theme.cSub
                    font.pixelSize: Theme.fsSub
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    lineHeight: 1.0
                }
            }
            MouseArea {
                anchors.fill: parent
                onClicked: {
                    if (modelData.time !== undefined && modelData.time >= 0 && playerPage.hasSong)
                        playerPage.seekRequested(modelData.time)
                }
            }
        }
    }
    // 无歌词 / 加载中 / 未下载 / 播放出错占位
    Text {
        visible: playerPage.placeholderText !== ""
        x: 80; y: 50; width: 236; height: 69
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        text: playerPage.placeholderText
        color: playerPage.lyricError ? Theme.error
               : (playerPage.hasSong ? Theme.cSub : Theme.cOff)
        font.pixelSize: Theme.fsBody
        font.weight: playerPage.lyricLoading ? Font.Normal : Font.Medium
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
    }

    // ── 进度条（可点按 / 拖动）──
    Text {
        x: 10; y: 118; width: 32; height: 13
        verticalAlignment: Text.AlignVCenter
        text: playerPage.fmtTime(playerPage.displayPosition)
        color: playerPage.seekDragging ? Theme.cBright : Theme.cSub
        font.pixelSize: Theme.fsCap
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
    }
    Item {
        id: progressTrack
        x: 42; y: 118; width: 236; height: 14
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 3; radius: 1.5
            color: "#2E3039"
        }
        Rectangle {
            id: progressFill
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, Math.min(progressTrack.width, progressTrack.width * playerPage.progress))
            height: 3; radius: 1.5
            visible: width > 0
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "#FF8578" }
                GradientStop { position: 1.0; color: "#E0453C" }
            }
        }
        Rectangle {
            id: progressKnob
            visible: playerPage.durationMs > 0
            width: playerPage.seekDragging ? 11 : 9
            height: width
            radius: width / 2
            color: "#FFFFFF"
            border.width: 2
            border.color: Theme.cRed
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(progressTrack.width - width,
                                      progressTrack.width * playerPage.progress - width / 2))
        }
        MouseArea {
            id: seekMouse
            anchors.fill: parent
            anchors.leftMargin: -4
            anchors.rightMargin: -4
            anchors.topMargin: -3
            anchors.bottomMargin: -3
            enabled: playerPage.canSeek
            onPressed: {
                if (playerPage.durationMs > 0) {
                    playerPage.seekDragging = true
                    playerPage.seekRatio = pureRatio(mouse.x)
                }
            }
            onPositionChanged: {
                if (playerPage.seekDragging) playerPage.seekRatio = pureRatio(mouse.x)
            }
            onReleased: {
                if (playerPage.seekDragging) {
                    var ratio = pureRatio(mouse.x)
                    var ms = Math.round(ratio * playerPage.durationMs)
                    playerPage.seekDragging = false
                    playerPage.seekRatio = ratio
                    if (playerPage.durationMs > 0) playerPage.seekRequested(ms)
                }
            }
            onCanceled: playerPage.seekDragging = false
            function pureRatio(mx) {
                var w = width > 0 ? width : 1
                return Math.max(0, Math.min(1, mx / w))
            }
        }
    }
    Text {
        x: 280; y: 118; width: 32; height: 13
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignRight
        text: playerPage.durationMs > 0 ? playerPage.fmtTime(playerPage.durationMs) : "--:--"
        color: Theme.cOff
        font.pixelSize: Theme.fsCap
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
    }

    // ── 底部控制栏（系统播放页样式：红色圆钮 + 实心白色上一首 / 下一首）──
    // 循环
    Item {
        x: 10; y: 135; width: 36; height: 34
        AppIcon {
            x: 9; y: 8
            size: 18
            name: "repeat"
            color: playerPage.repeatAll ? Theme.cRedSoft : Theme.cSub
            opacity: repeatMouse.pressed ? 0.6 : 1.0
        }
        MouseArea {
            id: repeatMouse
            anchors.fill: parent
            onClicked: playerPage.repeatToggled()
        }
    }

    // 上一首
    Item {
        id: prevBtn
        x: 62; y: 133; width: 40; height: 36
        scale: prevMouse.pressed ? 0.88 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        AppIcon {
            anchors.centerIn: parent
            size: 26
            name: "skip-back"
            color: Theme.cBright
            filled: true
            opacity: prevMouse.pressed ? 0.72 : 1.0
        }
        MouseArea {
            id: prevMouse
            anchors.fill: parent
            onClicked: playerPage.prevClicked()
        }
    }

    // 播放 / 暂停（加载中显示旋转指示）
    Rectangle {
        x: 139; y: 131; width: 42; height: 42; radius: 21
        color: "#22E0453C"
    }
    Rectangle {
        x: 142; y: 134; width: 36; height: 36; radius: 18
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#F25F55" }
            GradientStop { position: 1.0; color: "#C2332C" }
        }
        border.width: 1; border.color: "#66FF9A92"
        scale: playMouse.pressed ? 0.93 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        AppIcon {
            id: playIcon
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: playerPage.playing || playerPage.playState === "loading" ? 0 : 1
            size: 15
            visible: playerPage.playState !== "loading"
            name: playerPage.playing ? "pause" : "play"
            color: "#FFFFFF"
            filled: true
        }
        AppIcon {
            id: loadingIcon
            anchors.centerIn: parent
            visible: playerPage.playState === "loading"
            size: 16
            name: "loader-circle"
            color: "#FFFFFF"
            RotationAnimation on rotation {
                running: playerPage.visible && playerPage.playState === "loading"
                loops: Animation.Infinite
                from: 0
                to: 360
                duration: 900
                easing.type: Easing.Linear
            }
        }
    }
    MouseArea {
        id: playMouse
        x: 137; y: 132; width: 46; height: 40
        onClicked: playerPage.playPauseClicked()
    }

    // 下一首
    Item {
        id: nextBtn
        x: 218; y: 133; width: 40; height: 36
        scale: nextMouse.pressed ? 0.88 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        AppIcon {
            anchors.centerIn: parent
            size: 26
            name: "skip-forward"
            color: Theme.cBright
            filled: true
            opacity: nextMouse.pressed ? 0.72 : 1.0
        }
        MouseArea {
            id: nextMouse
            anchors.fill: parent
            onClicked: playerPage.nextClicked()
        }
    }

    // 队列
    Item {
        x: 274; y: 135; width: 36; height: 34
        AppIcon {
            x: 9; y: 8
            size: 18
            name: "list"
            color: Theme.cSub
            opacity: queueMouse.pressed ? 0.6 : 1.0
        }
        MouseArea {
            id: queueMouse
            anchors.fill: parent
            onClicked: playerPage.queueClicked()
        }
    }
}
