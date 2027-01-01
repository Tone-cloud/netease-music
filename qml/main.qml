import QtQuick 2.12
import NeteasePlayer 1.0
import "pages" as Pages
import "components"
import "components/Format.js" as Fmt

Rectangle {
    id: root
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.bgPrimary
    clip: true

    signal backButtonClicked()

    // 插件管理器会注入 pluginName
    property string pluginName: ""

    // ── 全局播放器 ──
    // 优先使用 PenMods 内嵌 FFmpeg 引擎（AudioEngine，由插件 C++ 侧创建、不随页面销毁），
    // 由插件完全控制队列与切歌；设备未部署 FFmpegPlayer 时回退宿主系统播放器。
    NeteasePlayer {
        id: sysPlayer
        onSourceChanged: if (!root.usingFfmpeg) root.handleSourceChanged()
        onFinished: if (!root.usingFfmpeg) Qt.callLater(root.handleTrackFinished)
        onErrorOccurred: function(msg) { if (!root.usingFfmpeg) root.handlePlayerError(msg) }
    }

    // 退出插件页（宿主会销毁页面）时停止内嵌引擎并释放媒体会话，避免留下无法控制的播放
    Component.onDestruction: {
        root.endMediaSession()
        if (root.usingFfmpeg && root.player) root.player.stop()
    }

    readonly property bool ffmpegEngineReady: (typeof AudioEngine !== "undefined"
                                               && AudioEngine !== null
                                               && AudioEngine.ready === true)
    property bool forceSystemPlayer: false
    readonly property bool usingFfmpeg: ffmpegEngineReady && !forceSystemPlayer
    property var player: usingFfmpeg ? AudioEngine : sysPlayer
    property bool mediaSessionOwned: false

    Connections {
        target: root.usingFfmpeg ? AudioEngine : null
        function onSourceChanged() { root.handleSourceChanged() }
        function onFinished() { Qt.callLater(root.handleTrackFinished) }
        function onErrorOccurred(message) { root.handleFfmpegError(message) }
        function onPositionChanged(ms) { if (root.usingFfmpeg) root.applyPlaybackPosition(ms) }
        function onDurationChanged(ms) { if (root.usingFfmpeg && ms > 0) root.playDuration = ms }
        function onPlaybackStateChanged(state) { root.handleEnginePlaybackState(state) }
    }

    // PenMods 媒体会话（系统下拉面板音乐控制区）：面板上的上一首 / 下一首走插件队列逻辑
    Connections {
        target: (typeof mediaSession !== "undefined" && mediaSession !== null) ? mediaSession : null
        function onPlayRequested() { if (root.playState !== "playing") root.togglePlayPause() }
        function onPauseRequested() { if (root.playState === "playing") root.togglePlayPause() }
        function onToggleRequested() { root.togglePlayPause() }
        function onNextRequested() { root.playNext(false) }
        function onPrevRequested() { root.playPrev(false) }
        function onStopRequested() { root.stopPlayback() }
        function onSeekRequested(position) { root.seekTo(position) }
        function onOpenRequested() { root.navigateTo("player") }
        function onSessionRevoked() { root.handleMediaSessionRevoked() }
    }

    // ── 页面路由 ──
    property string currentPage: "home"
    property var pageStack: []
    property bool _animating: false
    property var _pendingNav: null
    property bool _navForward: true
    property bool loginCheckInProgress: false
    property var pageStateCache: ({})

    // ── 全局数据 ──
    property string playlistId: ""
    property int playlistIdx: 0
    property var currentSong: null
    property var playlist: []
    property int currentIndex: -1
    property var userInfo: null
    property bool isLoggedIn: false
    property bool offlineMode: false
    property var globalPlayer: player
    property string searchKeyword: ""
    property var downloadedIds: []
    property var downloadedPaths: ({})
    property var downloadedPathsByName: ({})
    property var downloadedLevels: ({})           // songId -> level
    property var downloadedLevelsByPath: ({})     // path -> level
    property var downloadedFiles: []              // 已下载文件完整条目（id/name/artist/path/level）
    property bool transferBusy: false
    property real transferProgress: 0
    property real transferSpeed: 0
    property bool transferPaused: false
    property string transferLabel: ""
    property string transferFileName: ""
    property bool localDownloading: false
    property int downloadTick: 0

    // ── 喜欢 / 评论 / 循环 / 队列 ──
    property var likedMap: ({})
    property int currentCommentCount: 0
    property int commentCountToken: 0
    property bool repeatAll: false
    property bool queueVisible: false

    // ── 评论页参数 ──
    property string commentsSongId: ""
    property string commentsSongName: ""
    property int commentsTotal: 0

    // ── 播放状态（由本文件统一维护，页面只负责展示）──
    property string playState: "idle"        // idle | loading | playing | paused | error
    property string playStatus: "选择一首歌开始播放"
    property real playPosition: 0
    property real playDuration: 0
    property var lyricLines: []
    property int lyricIndex: -1
    property string prevLyricText: ""
    property string currentLyricText: ""
    property string nextLyricText: ""
    property string currentLyricTrans: ""
    property bool lyricLoading: false
    property int lyricToken: 0
    property var lyricCache: ({})          // 已解析歌词缓存（key -> lines），切歌/回听不再等待网络
    property var lyricCacheKeys: []
    property string mediaLyricMain: ""
    property string mediaLyricTrans: ""
    property bool mediaLyricSent: false
    readonly property real playProgress: playDuration > 0
                                            ? Math.max(0, Math.min(1, playPosition / playDuration)) : 0

    onCurrentSongChanged: root.loadCommentCountForCurrent()
    onUserInfoChanged: root.refreshLikedIds()

    // ── 页面栈函数 ──
    function stackContains(page) {
        for (var i = 0; i < pageStack.length; ++i) {
            if (pageStack[i] && pageStack[i].page === page) return true
        }
        return false
    }

    function savePageState(page, state) {
        if (!page) return
        if (!pageStateCache[page]) pageStateCache[page] = {}
        var target = pageStateCache[page]
        for (var key in state) target[key] = state[key]
    }

    function capturePageState(page) {
        var state = {}
        if (page === "playlist") {
            state.playlistId = playlistId
            state.playlistIdx = playlistIdx
        } else if (page === "comments") {
            state.commentsSongId = commentsSongId
            state.commentsSongName = commentsSongName
            state.commentsTotal = commentsTotal
        }
        return state
    }

    function restorePageState(page) {
        var state = pageStateCache[page] || {}
        if (page === "playlist") {
            if (state.playlistId !== undefined) playlistId = state.playlistId
            if (state.playlistIdx !== undefined) playlistIdx = state.playlistIdx
        } else if (page === "comments") {
            if (state.commentsSongId !== undefined) commentsSongId = state.commentsSongId
            if (state.commentsSongName !== undefined) commentsSongName = state.commentsSongName
            if (state.commentsTotal !== undefined) commentsTotal = state.commentsTotal
        }
    }

    function captureProps(page) {
        if (page === "playlist") return { id: playlistId, idx: playlistIdx }
        if (page === "comments") return { songId: commentsSongId, songName: commentsSongName, total: commentsTotal }
        return {}
    }

    function applyProps(page, props) {
        if (!props) return
        if (page === "playlist") {
            playlistId = props.id || ""
            playlistIdx = props.idx || 0
        } else if (page === "comments") {
            commentsSongId = props.songId || ""
            commentsSongName = props.songName || ""
            commentsTotal = props.total || 0
        }
    }

    // ── 页面路由：先退场（当前页滑动淡出）再切换页面入场，转场更连贯 ──
    function navigateTo(page, props) {
        if (_animating) return
        _pendingNav = { kind: "push", page: page, props: props || null }
        startPageNav(true)
    }

    function goBack() {
        if (_animating) return
        if (pageStack.length > 0 || currentPage !== "home") {
            _pendingNav = { kind: "pop" }
            startPageNav(false)
        } else {
            backButtonClicked()
        }
    }

    function startPageNav(forward) {
        _animating = true
        _navForward = forward
        pageNavAnim.stop()
        pageContainer.opacity = 1
        pageTranslate.x = 0
        exitSlideAnim.to = forward ? -10 : 12
        enterSlideAnim.to = 0
        pageNavAnim.restart()
        animGuardTimer.restart()
    }

    // 退场动画结束时真正切换页面状态（避免提前销毁旧页面导致动画中断）
    function commitPendingNav() {
        var nav = _pendingNav
        _pendingNav = null
        if (nav && nav.kind === "push") {
            savePageState(currentPage, capturePageState(currentPage))
            var newStack = pageStack.slice(0)
            newStack.push({ page: currentPage, props: captureProps(currentPage) })
            pageStack = newStack
            applyProps(nav.page, nav.props || {})
            if (!nav.props || Object.keys(nav.props).length === 0) restorePageState(nav.page)
            currentPage = nav.page
        } else if (nav && nav.kind === "pop") {
            savePageState(currentPage, capturePageState(currentPage))
            if (pageStack.length > 0) {
                var st = pageStack.slice(0)
                var prev = st.pop()
                var prevPage = prev && prev.page ? prev.page : currentPage
                if (prev && prev.props) applyProps(prevPage, prev.props)
                restorePageState(prevPage)
                currentPage = prevPage
                pageStack = st
            } else if (currentPage !== "home") {
                currentPage = "home"
            }
        }
    }

    // ── 页面容器（统一转场动画）──
    Item {
        id: pageContainer
        anchors.fill: parent
        opacity: 1
        transform: Translate { id: pageTranslate; x: 0 }

        SequentialAnimation {
            id: pageNavAnim
            ParallelAnimation {
                NumberAnimation {
                    id: exitOpacityAnim
                    target: pageContainer; property: "opacity"
                    to: 0.0
                    duration: 70
                    easing.type: Easing.InQuad
                }
                NumberAnimation {
                    id: exitSlideAnim
                    target: pageTranslate; property: "x"
                    to: -10
                    duration: 70
                    easing.type: Easing.InQuad
                }
            }
            ScriptAction {
                script: {
                    root.commitPendingNav()
                    pageContainer.opacity = 0.0
                    pageTranslate.x = root._navForward ? 12 : -12
                }
            }
            ParallelAnimation {
                NumberAnimation {
                    target: pageContainer; property: "opacity"
                    to: 1.0
                    duration: 180
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    id: enterSlideAnim
                    target: pageTranslate; property: "x"
                    to: 0
                    duration: 180
                    easing.type: Easing.OutCubic
                }
            }
            onFinished: {
                animGuardTimer.stop()
                root._animating = false
            }
        }

        Timer {
            id: animGuardTimer
            interval: 650
            onTriggered: {
                if (!root._animating) return
                pageNavAnim.stop()
                if (root._pendingNav !== null) root.commitPendingNav()
                pageContainer.opacity = 1
                pageTranslate.x = 0
                root._animating = false
            }
        }

        // ── 首页（推荐 / 发现）──
        Loader {
            id: homeLoader
            active: true
            visible: currentPage === "home"
            anchors.fill: parent
            sourceComponent: Component {
                Pages.HomePage {
                    currentSong: root.currentSong
                    playState: root.playState
                    onExitClicked: root.backButtonClicked()
                    onOpenSearch: root.navigateTo("search")
                    onOpenUser: root.navigateTo("user")
                    onOpenPlaylist: function(id) { root.navigateTo("playlist", { id: id }) }
                    onOpenToplist: root.navigateTo("toplist")
                    onOpenDaily: root.navigateTo("playlist", { id: "daily" })
                    onOpenPersonalFM: root.openPersonalFM()
                    onOpenPlayer: root.navigateTo("player")
                    onToastRequested: function(msg) { root.showToast(msg) }
                }
            }
        }

        // ── 搜索页 ──
        Loader {
            id: searchLoader
            active: currentPage === "search" || root.stackContains("search")
            visible: currentPage === "search"
            anchors.fill: parent
            sourceComponent: Component {
                Pages.SearchPage {
                    isLoggedIn: root.isLoggedIn
                    userId: root.userInfo ? root.userInfo.userId : ""
                    currentSong: root.currentSong
                    onBackClicked: root.goBack()
                    onPlaySong: function(song, contextSongs) { root.playSong(song, contextSongs) }
                    onOpenPlaylist: function(id) { root.navigateTo("playlist", { id: id }) }
                    onOpenComments: function(songId, songName) {
                        root.navigateTo("comments", { songId: songId, songName: songName, total: 0 })
                    }
                    onToastMessage: function(msg) { root.showToast(msg) }
                }
            }
        }

        // ── 歌单页 ──
        Loader {
            id: playlistLoader
            active: currentPage === "playlist" || root.stackContains("playlist")
            visible: currentPage === "playlist"
            anchors.fill: parent
            sourceComponent: Component {
                Pages.PlaylistPage {
                    playlistId: root.playlistId
                    currentSongId: root.currentSong ? String(root.currentSong.id) : ""
                    playing: root.playState === "playing"
                    downloadedIds: root.downloadedIds
                    downloadedLevels: root.downloadedLevels
                    pathResolver: root.localPathForSong
                    downloadTick: root.downloadTick
                    onBackClicked: root.goBack()
                    onPlaySong: function(song, contextSongs) { root.playSong(song, contextSongs) }
                    onPlayAll: function(songs) { root.playAll(songs) }
                    onToastMessage: function(msg) { root.showToast(msg) }
                    onBatchFinished: root.loadDownloadedIds()
                    onDownloadRequested: root.requestBatchDownload()
                    onLoaded: function(item) { if (root.playlistId) item.load(root.playlistId) }
                }
            }
        }

        // ── 排行榜页 ──
        Loader {
            id: toplistLoader
            active: currentPage === "toplist" || root.stackContains("toplist")
            visible: currentPage === "toplist"
            anchors.fill: parent
            sourceComponent: Component {
                Pages.ToplistPage {
                    onBackClicked: root.goBack()
                    onOpenPlaylist: function(id, index) { root.navigateTo("playlist", { id: "top_" + id, idx: index }) }
                    onLoaded: function(item) { }
                }
            }
        }

        // ── 播放页 ──
        Loader {
            id: playerLoader
            active: currentPage === "player" || root.stackContains("player")
            visible: currentPage === "player"
            anchors.fill: parent
            sourceComponent: Component {
                Pages.PlayerPage {
                    currentSong: root.currentSong
                    playlist: root.playlist
                    currentIndex: root.currentIndex
                    playState: root.playState
                    statusMessage: root.playStatus
                    durationMs: root.playDuration > 0 ? root.playDuration
                                 : (root.currentSong && root.currentSong.duration
                                    ? root.currentSong.duration : 0)
                    positionMs: root.playPosition
                    lyricLines: root.lyricLines
                    lyricIndex: root.lyricIndex
                    prevLyric: root.prevLyricText
                    currentLyric: root.currentLyricText
                    nextLyric: root.nextLyricText
                    hasLyrics: root.lyricLines.length > 0
                    lyricActive: root.lyricIndex >= 0
                    lyricLoading: root.lyricLoading
                    lyricTrans: root.lyricIndex >= 0 ? root.currentLyricTrans : ""
                    liked: root.isSongLiked(root.currentSong)
                    commentCount: root.currentCommentCount
                    repeatAll: root.repeatAll
                    isLoggedIn: root.isLoggedIn
                    downloadTick: root.downloadTick
                    downloadBusy: root.localDownloading && root.currentSong
                                  && root.transferFileName === (root.currentSong.name || "")
                    downloadProgress: root.transferProgress
                    downloadSpeed: root.transferSpeed
                    downloadPaused: root.transferPaused
                    timerActive: root.shutdownActive
                    timerText: root.shutdownRemainingText
                    downloadedLevel: {
                        root.downloadTick
                        if (!root.currentSong) return ""
                        return root.songLevel(root.currentSong)
                    }
                    pathResolver: root.localPathForSong
                    onBackClicked: root.goBack()
                    onPrevClicked: root.playPrev(false)
                    onNextClicked: root.playNext(false)
                    onPlayPauseClicked: root.togglePlayPause()
                    onCommentClicked: root.openCommentsForCurrent()
                    onLikeClicked: root.toggleLikeCurrent()
                    onRepeatToggled: {
                        root.repeatAll = !root.repeatAll
                        root.showToast(root.repeatAll ? "列表循环" : "顺序播放")
                    }
                    onDownloadRequested: function(song, withLyrics) { root.requestSongDownload(song, withLyrics) }
                    onUpgradeRequested: function(song) { root.requestSongDownload(song, true, true) }
                    onDownloadPauseToggled: root.togglePauseDownload()
                    onQueueClicked: root.queueVisible = true
                    onTimerClicked: root.openTimerSheet()
                    onSeekRequested: function(ms) { root.seekTo(ms) }
                }
            }
        }

        // ── 评论页 ──
        Loader {
            id: commentsLoader
            active: currentPage === "comments" || root.stackContains("comments")
            visible: currentPage === "comments"
            anchors.fill: parent
            sourceComponent: Component {
                Pages.CommentsPage {
                    songId: root.commentsSongId
                    songName: root.commentsSongName
                    isLoggedIn: root.isLoggedIn
                    total: root.commentsTotal
                    onBackClicked: root.goBack()
                    onCommentCountChanged: function(total) {
                        root.commentsTotal = total
                        if (root.currentSong && String(root.currentSong.id) === root.commentsSongId)
                            root.currentCommentCount = total
                    }
                    onToastMessage: function(msg) { root.showToast(msg) }
                }
            }
        }

        // ── 用户页 ──
        Loader {
            id: userLoader
            active: currentPage === "user" || root.stackContains("user")
            visible: currentPage === "user"
            anchors.fill: parent
            sourceComponent: Component {
                Pages.UserPage {
                    userInfo: root.userInfo
                    offlineMode: root.offlineMode
                    onBackClicked: root.goBack()
                    onOpenLogin: root.navigateTo("login")
                    onOpenPlaylist: function(id) { root.navigateTo("playlist", { id: id }) }
                    onOpenLocal: root.navigateTo("local")
                    onToggleOfflineMode: function(on) { root.setOfflineMode(on) }
                    onLogout: function() {
                        ApiClient.logout(function() {
                            root.isLoggedIn = false
                            root.userInfo = null
                            root.likedMap = ({})
                            root.showToast("已退出登录")
                        })
                    }
                }
            }
        }

        // ── 本地音乐页 ──
        Loader {
            id: localLoader
            active: currentPage === "local" || root.stackContains("local")
            visible: currentPage === "local"
            anchors.fill: parent
            sourceComponent: Component {
                Pages.LocalMusicPage {
                    player: sysPlayer
                    offlineMode: root.offlineMode
                    onBackClicked: root.goBack()
                    onPlayLocal: function(file, contextSongs) { root.playLocal(file, contextSongs) }
                    onToastMessage: function(msg) { root.showToast(msg) }
                    onLoaded: function(item) { }
                }
            }
        }

        // ── 登录页（扫码 / 短信）──
        Loader {
            id: loginLoader
            active: currentPage === "login"
            visible: currentPage === "login"
            anchors.fill: parent
            sourceComponent: Component {
                Pages.LoginPage {
                    onBackClicked: root.goBack()
                    onLoggedIn: {
                        root.showToast("登录成功")
                        root.checkLogin()
                        root.goBack()
                    }
                }
            }
        }
    }

    Connections {
        target: root
        function onPlaylistIdChanged() {
            if (playlistLoader.item && root.currentPage === "playlist" && root.playlistId)
                playlistLoader.item.load(root.playlistId)
        }
    }

    // ── 全局播放队列弹层 ──
    QueuePanel {
        id: queuePanel
        visible: root.queueVisible
        playlist: root.playlist
        currentIndex: root.currentIndex
        downloadedIds: root.downloadedIds
        downloadedLevels: root.downloadedLevels
        pathResolver: root.localPathForSong
        onCloseClicked: root.queueVisible = false
        onIndexClicked: function(index) {
            root.queueVisible = false
            root.playIndex(index)
        }
        onDownloadClicked: function(song) { root.requestSongDownload(song, true) }
    }

    // ── 下载音质选择弹层（批量 / 单曲共用）──
    QualitySheet {
        id: qualitySheet
        onSelected: function(level) { root.onQualitySelected(level) }
        onCancelled: root.qualityMode = ""
    }

    // ── 定时关机弹层（实际计时与关机由宿主 musicPlayer 执行，退出插件页仍生效）──
    TimerSheet {
        id: timerSheet
        active: root.shutdownActive
        minutes: root.shutdownMinutes
        remainingText: root.shutdownRemainingText
        supported: root.shutdownSupported
        onDurationSelected: function(mins) { root.setShutdownTimer(mins) }
        onCancelRequested: root.cancelShutdownTimer()
    }

    // ── 定时关机状态 ──
    property bool shutdownSupported: false
    property bool shutdownActive: false
    property int shutdownMinutes: 0
    property real shutdownEndAt: 0
    property real shutdownRemainingMs: 0
    readonly property string shutdownRemainingText: {
        if (!root.shutdownActive) return ""
        if (root.shutdownMinutes <= 0) return "播放结束"
        var total = Math.max(0, Math.ceil(root.shutdownRemainingMs / 1000))
        var h = Math.floor(total / 3600)
        var m = Math.floor((total % 3600) / 60)
        var s = total % 60
        var mm = (m < 10 ? "0" : "") + m
        var ss = (s < 10 ? "0" : "") + s
        return h > 0 ? (h + ":" + mm + ":" + ss) : (mm + ":" + ss)
    }

    Timer {
        id: shutdownTick
        interval: 500
        repeat: true
        running: root.shutdownActive
        onTriggered: root.tickShutdownTimer()
    }

    Connections {
        target: (typeof musicPlayer !== "undefined" && musicPlayer !== null) ? musicPlayer : null
        function onShutdownTimerChanged() { root.syncShutdownFromHost(true) }
    }

    function hostMusicPlayer() {
        if (typeof musicPlayer === "undefined" || musicPlayer === null) return null
        return musicPlayer
    }

    function refreshShutdownSupport() {
        var mp = root.hostMusicPlayer()
        root.shutdownSupported = !!(mp && typeof mp.setShutdownTimerMinutes === "function"
                                        && typeof mp.cancelShutdownTimer === "function")
        if (!root.shutdownSupported) {
            root.clearShutdownState()
            return
        }
        root.syncShutdownFromHost(false)
    }

    function clearShutdownState() {
        root.shutdownActive = false
        root.shutdownMinutes = 0
        root.shutdownEndAt = 0
        root.shutdownRemainingMs = 0
    }

    // keepDeadline=true 表示宿主信号由本插件操作触发，保留本地精确倒计时；
    // false 表示首次同步 / 外部改动（如系统播放页开启），按当前时间估算截止点。
    function syncShutdownFromHost(keepDeadline) {
        var mp = root.hostMusicPlayer()
        if (!mp) { root.clearShutdownState(); return }
        var enabled = mp.shutdownTimerEnabled === true
        var mins = Number(mp.shutdownTimerMinutes || 0)
        if (!enabled) { root.clearShutdownState(); return }
        var same = root.shutdownActive && root.shutdownMinutes === mins && root.shutdownEndAt > 0
        root.shutdownActive = true
        root.shutdownMinutes = mins
        if (!keepDeadline || !same) {
            root.shutdownEndAt = Date.now() + mins * 60000
            root.shutdownRemainingMs = Math.max(0, root.shutdownEndAt - Date.now())
        }
    }

    function openTimerSheet() {
        if (!root.shutdownSupported) {
            root.showToast("当前系统不支持定时关机")
            return
        }
        root.syncShutdownFromHost(!root.shutdownActive)
        timerSheet.open()
    }

    function setShutdownTimer(mins) {
        var m = Math.round(Number(mins) || 0)
        if (m <= 0) return
        var mp = root.hostMusicPlayer()
        if (!mp || typeof mp.setShutdownTimerMinutes !== "function") {
            root.showToast("当前系统不支持定时关机")
            return
        }
        root.shutdownActive = true
        root.shutdownMinutes = m
        root.shutdownEndAt = Date.now() + m * 60000
        root.shutdownRemainingMs = m * 60000
        mp.setShutdownTimerMinutes(m)
        root.showToast("已设置 " + m + " 分钟后关机")
    }

    function cancelShutdownTimer() {
        var mp = root.hostMusicPlayer()
        if (mp) {
            if (typeof mp.cancelShutdownTimer === "function") mp.cancelShutdownTimer()
            if (mp.shutdownAfterPlaylist === true) mp.shutdownAfterPlaylist = false
        }
        root.clearShutdownState()
        root.showToast("已取消定时关机")
    }

    function tickShutdownTimer() {
        if (!root.shutdownActive) return
        var mp = root.hostMusicPlayer()
        if (mp && mp.shutdownTimerEnabled !== true) {
            root.clearShutdownState()
            return
        }
        root.shutdownRemainingMs = Math.max(0, root.shutdownEndAt - Date.now())
    }

    // ── 启动后端 ──
    function startBackend() {
        ApiClient.ping(function(ok) {
            if (!ok) {
                root.showToast("后端初始化失败")
                return
            }
            ApiClient.offlineMode(function(d) {
                if (d && d.code === 200) root.offlineMode = !!d.offline
            })
            checkLogin()
            refreshHome()
            loadDownloadedIds()
        })
    }

    function refreshHome() {
        if (homeLoader.item && typeof homeLoader.item.loadRecommend === "function")
            homeLoader.item.loadRecommend()
    }

    function loadDownloadedIds() {
        ApiClient.downloadList(function(d) {
            if (d && d.code === 200 && d.files) {
                var ids = []
                var paths = ({})
                var pathsByName = ({})
                var levels = ({})
                var levelsByPath = ({})
                var files = []
                for (var i = 0; i < d.files.length; i++) {
                    var f = d.files[i]
                    if (!f || !f.path) continue
                    var lv = Fmt.normalizeLevel(f.level || "")
                    if (!f.level) lv = ""
                    files.push({
                        id: f.id !== undefined && f.id !== null ? String(f.id) : "",
                        name: f.name || "",
                        artist: f.artist || "",
                        path: f.path,
                        lrcPath: f.lrcPath || "",
                        hasLrc: !!f.lrc,
                        level: lv,
                        index: f.index || 0
                    })
                    if (f.name) {
                        pathsByName[String(f.name).trim().toLowerCase()] = f.path
                    }
                    if (f.id !== undefined && f.id !== null && String(f.id) !== "") {
                        var sid = String(f.id)
                        ids.push(f.id)
                        paths[sid] = f.path
                        if (lv !== "") levels[sid] = lv
                    }
                    if (lv !== "") levelsByPath[f.path] = lv
                }
                files.sort(function(a, b) {
                    if (a.index > 0 && b.index > 0 && a.index !== b.index) return a.index - b.index
                    if (a.index > 0 && b.index <= 0) return -1
                    if (b.index > 0 && a.index <= 0) return 1
                    return String(a.name).localeCompare(String(b.name))
                })
                root.downloadedIds = ids
                root.downloadedPaths = paths
                root.downloadedPathsByName = pathsByName
                root.downloadedLevels = levels
                root.downloadedLevelsByPath = levelsByPath
                root.downloadedFiles = files
                root.downloadTick += 1
            }
        }, function(e) { console.log("[download] 加载已下载列表失败:", e) })
    }

    // 统一查询：某首歌已下载的音质（song.level 优先，其次已下载映射）
    function songLevel(song) {
        if (!song) return ""
        if (song.level && song.level !== "") return Fmt.normalizeLevel(song.level)
        var id = String(song.id !== undefined && song.id !== null ? song.id : "")
        if (id !== "" && root.downloadedLevels[id]) return root.downloadedLevels[id]
        var p = localPathForSong(song)
        if (p !== "" && root.downloadedLevelsByPath[p]) return root.downloadedLevelsByPath[p]
        return ""
    }

    function checkLogin() {
        if (loginCheckInProgress) return
        loginCheckInProgress = true
        ApiClient.loginStatus(function(d) {
            loginCheckInProgress = false
            if (d && d.code === 200 && d.profile) {
                isLoggedIn = true
                userInfo = d.profile
                offlineMode = !!d.offline
                if (!offlineMode) autoSignin()
            } else {
                isLoggedIn = false
                userInfo = null
                root.likedMap = ({})
            }
        }, function(e) {
            loginCheckInProgress = false
            console.log("[login] 检查登录状态错误:", e)
        })
    }

    function setOfflineMode(on) {
        ApiClient.setOfflineMode(on, function(d) {
            if (d && d.code === 200) {
                root.offlineMode = !!d.offline
                root.showToast(root.offlineMode ? "已开启离线模式" : "已关闭离线模式")
                checkLogin()
            } else {
                root.showToast("设置失败")
            }
        }, function(e) { root.showToast("设置离线模式失败: " + e) })
    }

    property string lastSigninDate: ""
    function autoSignin() {
        var now = new Date()
        var today = now.getFullYear() + "-" + (now.getMonth() + 1) + "-" + now.getDate()
        if (lastSigninDate === today) return
        lastSigninDate = today
        ApiClient.dailySignin(function(d) {
            if (d && d.code === 200) root.showToast("签到成功 +3经验")
        }, function(e) {})
    }

    function openPersonalFM() {
        root.navigateTo("playlist", { id: "fm" })
    }

    // ══════════════════════════════════════════════
    // 喜欢 / 评论数
    // ══════════════════════════════════════════════
    function isLocalSong(song) {
        if (!song) return false
        return song.isLocal === true || String(song.id).indexOf("local:") === 0
    }

    function isSongLiked(song) {
        if (!song || root.isLocalSong(song)) return false
        return root.likedMap[String(song.id)] === true
    }

    function refreshLikedIds() {
        if (!root.isLoggedIn || !root.userInfo || !root.userInfo.userId) {
            root.likedMap = ({})
            return
        }
        ApiClient.likeList(root.userInfo.userId, function(d) {
            if (d && d.code === 200 && d.ids) {
                var map = {}
                for (var i = 0; i < d.ids.length; ++i) map[String(d.ids[i])] = true
                root.likedMap = map
            }
        }, function(e) { console.log("[like] 加载喜欢列表失败:", e) })
    }

    function toggleLikeCurrent() {
        if (!root.currentSong) {
            root.showToast("还没有选择歌曲")
            return
        }
        if (root.isLocalSong(root.currentSong)) {
            root.showToast("本地歌曲暂不支持喜欢")
            return
        }
        if (!root.isLoggedIn) {
            root.showToast("请先登录后再喜欢歌曲")
            return
        }
        var song = root.currentSong
        var key = String(song.id)
        var next = !(root.likedMap[key] === true)
        var map = {}
        for (var k in root.likedMap) map[k] = root.likedMap[k]
        if (next) map[key] = true
        else delete map[key]
        root.likedMap = map
        ApiClient.like(song.id, next, function(d) {
            if (d && d.code === 200) {
                root.showToast(next ? "已喜欢：" + (song.name || "") : "已取消喜欢")
            } else {
                root.refreshLikedIds()
                root.showToast("操作失败，请稍后重试")
            }
        }, function(e) {
            root.refreshLikedIds()
            root.showToast("操作失败：" + e)
        })
    }

    function loadCommentCountForCurrent() {
        if (!root.currentSong || root.isLocalSong(root.currentSong)) {
            root.currentCommentCount = 0
            return
        }
        var sid = String(root.currentSong.id)
        var token = ++root.commentCountToken
        ApiClient.comments(sid, 0, 1, 0, function(d) {
            if (token !== root.commentCountToken) return
            if (d && d.code === 200) root.currentCommentCount = d.total || 0
        }, function(e) {})
    }

    function openCommentsForCurrent() {
        if (!root.currentSong) {
            root.showToast("还没有选择歌曲")
            return
        }
        if (root.isLocalSong(root.currentSong)) {
            root.showToast("本地歌曲暂无评论")
            return
        }
        root.navigateTo("comments", {
            songId: String(root.currentSong.id),
            songName: root.currentSong.name || "",
            total: root.currentCommentCount
        })
    }

    function seekTo(ms) {
        if (!root.currentSong) return
        // 仅播放 / 暂停状态允许跳转（未加载或未下载时拖动进度条不生效）
        if (root.playState !== "playing" && root.playState !== "paused") return
        var target = Math.round(Number(ms) || 0)
        if (target < 0) target = 0
        if (root.playDuration > 0 && target > root.playDuration) target = Math.round(root.playDuration)
        var ok = false
        if (player && typeof player.seekTo === "function") {
            ok = player.seekTo(target)
        }
        if (ok) {
            root.applyPlaybackPosition(target)
            root.syncMediaSession()
        } else {
            root.showToast("当前系统播放器暂不支持拖动进度")
        }
    }

    // ══════════════════════════════════════════════
    // 播放队列（插件歌单顺序，完全由插件控制）
    // ══════════════════════════════════════════════

    function localPathForSong(song) {
        if (!song) return ""
        if (song.localPath && song.localPath !== "") return song.localPath
        if (song.isLocal) return ""
        var idKey = (song.id !== undefined && song.id !== null) ? String(song.id) : ""
        var nameKey = String(song.name || "").trim().toLowerCase()
        var p = ""
        if (idKey !== "") p = root.downloadedPaths[idKey] || ""
        if ((!p || p === "") && nameKey !== "") p = root.downloadedPathsByName[nameKey] || ""
        if (!p || p === "") {
            // 已下载列表兜底（避免地图尚未刷新 / 名称匹配偏差时误判未下载）
            for (var i = 0; i < root.downloadedFiles.length; ++i) {
                var f = root.downloadedFiles[i]
                if (!f || !f.path) continue
                if ((idKey !== "" && String(f.id) === idKey && String(f.id) !== "")
                        || (nameKey !== "" && String(f.name || "").trim().toLowerCase() === nameKey)) {
                    p = f.path
                    break
                }
            }
        }
        if ((!p || p === "") && idKey !== "" && typeof ApiClient !== "undefined" && ApiClient
                && typeof ApiClient.localPathOf === "function") {
            // 同步查询本地库（刚下载完成但列表还没刷新时也能立刻切歌）
            p = ApiClient.localPathOf(song.id, song.name || "") || ""
        }
        return p || ""
    }

    function ensureSongPath(song) {
        if (!song) return ""
        var p = localPathForSong(song)
        song.localPath = p
        song.downloaded = p !== ""
        return p
    }

    function findSongIndex(song) {
        if (!song) return -1
        for (var i = 0; i < playlist.length; i++) {
            var s = playlist[i]
            if (!s) continue
            if (song.id !== undefined && song.id !== null && String(s.id) === String(song.id)
                    && (song.isLocal !== true || s.isLocal === true)) return i
            if (song.isLocal === true && s.localPath && s.localPath === song.path) return i
        }
        return -1
    }

    // 按队列顺序查找下一首/上一首已下载歌曲；wrap=true 时循环
    function findPlayable(from, step, wrap) {
        var n = playlist.length
        if (n === 0) return -1
        for (var c = 1; c <= n; c++) {
            var idx = from + step * c
            if (wrap) idx = ((idx % n) + n) % n
            else if (idx < 0 || idx >= n) return -1
            var s = playlist[idx]
            if (!s) continue
            if (ensureSongPath(s) !== "") return idx
        }
        return -1
    }

    // 同一首歌仍在播放 / 暂停 / 加载中：点击列表时只进入播放页，不重新起播
    function isSameSongPlaying(song) {
        if (!song || !root.currentSong) return false
        if (root.playState !== "playing" && root.playState !== "paused" && root.playState !== "loading")
            return false
        var p = root.localPathForSong(song)
        var curP = root.localPathForSong(root.currentSong)
        if (p === "" || curP === "") return false
        if (String(p).replace(/\\/g, "/") !== String(curP).replace(/\\/g, "/")) return false
        if (song.isLocal === true || root.currentSong.isLocal === true)
            return song.isLocal === true && root.currentSong.isLocal === true
        var a = (song.id !== undefined && song.id !== null) ? String(song.id) : ""
        var b = (root.currentSong.id !== undefined && root.currentSong.id !== null) ? String(root.currentSong.id) : ""
        if (a !== "" && b !== "" && a !== b) return false
        return true
    }

    // 切到未下载歌曲：停掉仍在播放的上一首并清空旧歌词 / 进度，避免旧歌继续出声或滚动旧歌词
    function stopForUnavailableSong() {
        if (root.usingFfmpeg) {
            if (root.player && typeof root.player.stop === "function") root.player.stop()
        } else if (sysPlayer.source !== "" && sysPlayer.hostPlayState() === 0) {
            sysPlayer.togglePause()
        }
        root.lyricToken += 1
        root.lyricLoading = false
        root.resetLyrics()
        root.playPosition = 0
        root.playDuration = 0
        root.playState = "idle"
        root.playStatus = "未下载，请先下载歌曲"
        root.endMediaSession()
        root.showToast("请先下载歌曲")
    }

    function startPlayback() {
        if (!currentSong) return
        var path = ensureSongPath(currentSong)
        if (path === "") {
            root.stopForUnavailableSong()
            return
        }
        root.playPosition = 0
        root.playDuration = 0
        loadLyrics(currentSong)
        root.playState = "loading"
        root.playStatus = "正在打开歌曲..."
        if (root.usingFfmpeg) {
            // 内嵌引擎走独立音频输出：先暂停宿主系统播放器，避免两路声音互相抢占
            if (sysPlayer.source !== "" && sysPlayer.hostPlayState() === 0) sysPlayer.togglePause()
        }
        player.play(path)
        root.syncMediaSession()
    }

    function playCurrent() {
        if (!currentSong) {
            root.showToast("还没有选择歌曲")
            return
        }
        startPlayback()
    }

    // 播放列表中的某一首：队列 = contextSongs（插件列表），并立即按列表顺序播放
    function playSong(song, contextSongs) {
        if (!song) return
        // 同一首歌仍在播放（例如退出播放页回到歌单再次点击）：只进入播放页，不从头重播
        if (root.isSameSongPlaying(song)) {
            if (contextSongs && contextSongs.length > 0) {
                for (var k = 0; k < contextSongs.length; ++k) {
                    var cs = contextSongs[k]
                    if (!cs) continue
                    if (String(cs.id || "") === String(song.id || "")
                            && (cs.isLocal === true) === (song.isLocal === true)) {
                        playlist = contextSongs.slice(0)
                        currentIndex = k
                        break
                    }
                }
            }
            navigateTo("player")
            return
        }
        if (contextSongs && contextSongs.length > 0) playlist = contextSongs.slice(0)
        var idx = findSongIndex(song)
        if (idx < 0) {
            var q = playlist.slice(0)
            q.push(song)
            playlist = q
            idx = q.length - 1
        }
        currentIndex = idx
        currentSong = playlist[idx]
        ensureSongPath(currentSong)
        navigateTo("player")
        startPlayback()
    }

    // 播放全部：按歌单顺序从第一首已下载歌曲开始
    function playAll(songs) {
        if (!songs || songs.length === 0) return
        playlist = songs.slice(0)
        var start = findPlayable(-1, 1, false)
        if (start < 0) {
            currentIndex = 0
            currentSong = playlist[0]
            navigateTo("player")
            root.playState = "idle"
            root.playStatus = "歌单还没有已下载歌曲，请先下载"
            root.showToast("请先下载歌曲")
            return
        }
        currentIndex = start
        currentSong = playlist[start]
        navigateTo("player")
        startPlayback()
    }

    function playIndex(idx, force) {
        if (idx < 0 || idx >= playlist.length) return
        // 队列里点到正在播放的当前曲目：不重播（暂停中点击 / 上下曲切歌 / 自动切歌传 force=true 时照常播放）
        if (!force && idx === currentIndex
                && (root.playState === "playing" || root.playState === "loading")
                && root.isSameSongPlaying(playlist[idx])) return
        currentIndex = idx
        currentSong = playlist[idx]
        startPlayback()
    }

    function playNext(auto) {
        if (playlist.length === 0) return
        var idx = findPlayable(currentIndex, 1, !auto)
        if (idx < 0 && auto && root.repeatAll) idx = findPlayable(-1, 1, false)
        if (idx < 0) {
            if (auto) {
                root.playState = "idle"
                root.playStatus = "本歌单已播放完毕"
                root.syncMediaSession()
                root.showToast("本歌单已播放完毕")
            } else {
                root.showToast("没有可播放的已下载歌曲")
            }
            return
        }
        playIndex(idx, true)
    }

    function playPrev(auto) {
        if (playlist.length === 0) return
        var idx = findPlayable(currentIndex, -1, true)
        if (idx < 0) {
            root.showToast("没有可播放的已下载歌曲")
            return
        }
        playIndex(idx, true)
    }

    function togglePlayPause() {
        if (!currentSong) {
            root.showToast("还没有选择歌曲")
            return
        }
        if (root.playState === "playing") {
            player.togglePause()
            root.playState = "paused"
            root.playStatus = "已暂停"
            root.syncMediaSession()
        } else if (root.playState === "paused") {
            player.togglePause()
            root.playState = "playing"
            root.playStatus = "正在播放"
            root.syncMediaSession()
        } else {
            startPlayback()
        }
    }

    // 按播放源路径匹配当前歌曲与队列下标（插件内 / 系统面板 / 退出重进后切歌均走这里）
    function matchSongToSource(src) {
        var norm = String(src || "").replace(/\\/g, "/")
        if (norm === "") return
        var i
        for (i = 0; i < root.playlist.length; ++i) {
            var p = root.ensureSongPath(root.playlist[i])
            if (p !== "" && String(p).replace(/\\/g, "/") === norm) {
                if (root.currentIndex !== i || root.currentSong !== root.playlist[i]) {
                    root.currentIndex = i
                    root.currentSong = root.playlist[i]
                }
                return
            }
        }
        // 不在当前队列（例如退出重进后系统播放页切歌）：从已下载列表反查
        for (i = 0; i < root.downloadedFiles.length; ++i) {
            var f = root.downloadedFiles[i]
            if (f && f.path && String(f.path).replace(/\\/g, "/") === norm) {
                var song = {
                    id: f.id, name: f.name, artist: f.artist, album: "", cover: "",
                    localPath: f.path, localLrcPath: f.lrcPath || "", hasLrc: f.hasLrc,
                    downloaded: true, level: f.level || "", isLocal: false
                }
                if (!root.currentSong || String(root.currentSong.id) !== String(song.id)
                        || root.isLocalSong(root.currentSong)) {
                    root.playlist = [song]
                    root.currentIndex = 0
                    root.currentSong = song
                }
                return
            }
        }
    }

    function handleSourceChanged() {
        var src = String(player.source || "")
        if (src === "") return
        // 系统播放器回退模式没有独立的播放状态信号，仍在 source 变化时置为播放中
        if (!root.usingFfmpeg) {
            root.playState = "playing"
            root.playStatus = "正在播放"
        }
        root.matchSongToSource(src)
        if (!root.usingFfmpeg) root.syncMediaSession()
    }

    // 内嵌 FFmpeg 引擎真实播放状态同步：0=Stopped 1=Playing 2=Paused 3=Loading。
    // 修复同一路径再次播放（source 未变化）时页面停留「加载中」以及媒体会话停留在「暂停」的问题。
    function handleEnginePlaybackState(state) {
        if (!root.usingFfmpeg) return
        var st = Number(state)
        if (st === 3) {
            // Loading：保持加载提示；媒体会话按播放中上报，避免下拉面板显示暂停
            if (root.playState !== "paused" && root.playState !== "idle" && root.playState !== "error") {
                if (root.playState !== "loading") {
                    root.playState = "loading"
                    root.playStatus = "正在打开歌曲..."
                }
                root.syncMediaSession()
            }
        } else if (st === 1) {
            root.matchSongToSource(String(player.source || ""))
            if (root.playState !== "playing") {
                root.playState = "playing"
                root.playStatus = "正在播放"
            }
            root.syncMediaSession()
        } else if (st === 2) {
            // EOF 时引擎也会先切到 Paused，随后触发 finished 自动续播；这里只同步暂停态
            if (root.playState === "playing" || root.playState === "loading" || root.playState === "paused") {
                if (root.playState !== "paused") {
                    root.playState = "paused"
                    root.playStatus = "已暂停"
                }
                root.syncMediaSession()
            }
        }
    }

    function hasMediaSession() {
        return typeof mediaSession !== "undefined" && mediaSession !== null
    }

    // 把当前播放状态同步到 PenMods 媒体会话（仅内嵌 FFmpeg 引擎模式；系统播放器回退模式会与宿主冲突）
    function syncMediaSession() {
        if (!root.hasMediaSession()) return
        if (!root.usingFfmpeg) return
        var begun = false
        if (!root.mediaSessionOwned) {
            if (!root.currentSong || root.playState === "idle" || root.playState === "error") return
            if (mediaSession.begin("com.netease.music") === false) return
            root.mediaSessionOwned = true
            begun = true
        }
        var song = root.currentSong
        if (song) {
            mediaSession.title = song.name || ""
            mediaSession.artist = song.artist || ""
            mediaSession.album = song.album || ""
            mediaSession.cover = song.cover || ""
            if (root.playDuration > 0) mediaSession.duration = Math.round(root.playDuration)
            else if (song.duration) mediaSession.duration = Math.round(song.duration)
            mediaSession.position = Math.round(root.playPosition || 0)
            if (typeof mediaSession.setLyrics === "function")
                root.syncMediaLyric(begun)
        }
        // loading 期间也上报播放中（音频即将输出），避免系统下拉面板停在暂停态
        mediaSession.playState = root.playState === "paused" ? 2
                                : ((root.playState === "playing" || root.playState === "loading") ? 1 : 0)
    }

    // 把当前歌词行（及翻译）同步到媒体会话（下拉控制面板显示歌词）；内容不变时不重复下发
    function syncMediaLyric(force) {
        if (!root.hasMediaSession()) return
        if (!root.usingFfmpeg || !root.mediaSessionOwned) return
        if (typeof mediaSession.setLyrics !== "function") return
        var main = ""
        var trans = ""
        if (root.lyricLines.length > 0) {
            // 开场前（尚未到第一句时间）面板先展示第一句，避免空白
            main = root.currentLyricText || ""
            trans = root.lyricIndex >= 0 ? (root.currentLyricTrans || "") : ""
        }
        if (!force && root.mediaLyricSent && main === root.mediaLyricMain && trans === root.mediaLyricTrans)
            return
        root.mediaLyricSent = true
        root.mediaLyricMain = main
        root.mediaLyricTrans = trans
        mediaSession.setLyrics(main, trans)
    }

    function endMediaSession() {
        root.mediaLyricSent = false
        root.mediaLyricMain = ""
        root.mediaLyricTrans = ""
        if (!root.hasMediaSession()) return
        if (!root.mediaSessionOwned) return
        root.mediaSessionOwned = false
        if (typeof mediaSession.end === "function") mediaSession.end("com.netease.music")
    }

    function stopPlayback() {
        if (root.usingFfmpeg) player.stop()
        else if (sysPlayer.hostPlayState() === 0) sysPlayer.togglePause()
        root.playState = "idle"
        root.playStatus = "已停止"
        root.playPosition = 0
        root.endMediaSession()
    }

    function handleMediaSessionRevoked() {
        root.mediaSessionOwned = false
        root.mediaLyricSent = false
        root.mediaLyricMain = ""
        root.mediaLyricTrans = ""
        if (root.usingFfmpeg) player.stop()
        root.playState = "idle"
        root.playStatus = "已停止"
        root.playPosition = 0
    }

    function handleFfmpegError(message) {
        console.log("[player] ffmpeg engine error:", message)
        if (!root.usingFfmpeg) return
        // 内嵌引擎出错：永久回退到系统播放器并重播当前歌曲
        root.endMediaSession()
        if (root.player && typeof root.player.stop === "function") root.player.stop()
        root.forceSystemPlayer = true
        root.showToast("外部播放器不可用，已切换系统播放器")
        if (root.currentSong) {
            root.playState = "idle"
            Qt.callLater(root.startPlayback)
        }
    }

    function handlePlayerError(msg) {
        root.playState = "error"
        root.playStatus = "播放错误: " + msg
        root.showToast("播放错误: " + msg)
    }

    // 播放结束：严格按插件歌单顺序续播下一首已下载歌曲
    function handleTrackFinished() {
        if (playlist.length === 0) return
        root.playPosition = 0
        playNext(true)
    }

    // 本地音乐：队列 = 当前文件夹的本地歌曲列表
    function playLocal(file, contextFiles) {
        if (!file) return
        var files = (contextFiles && contextFiles.length > 0) ? contextFiles : [file]
        var q = []
        for (var i = 0; i < files.length; i++) {
            var f = files[i]
            q.push({
                id: "local:" + f.path,
                name: f.name || "未知歌曲",
                artist: f.artist || "本地音乐",
                album: "",
                cover: "",
                localPath: f.path,
                lrcPath: f.lrcPath || "",
                downloaded: true,
                isLocal: true
            })
        }
        playlist = q
        var idx = 0
        for (var j = 0; j < q.length; j++) {
            if (q[j].localPath === file.path) { idx = j; break }
        }
        // 同一首本地歌曲仍在播放：只进入播放页，保留进度不重播
        if (root.isSameSongPlaying(q[idx])) {
            currentIndex = idx
            navigateTo("player")
            return
        }
        currentIndex = idx
        currentSong = q[idx]
        navigateTo("player")
        startPlayback()
    }

    // ── 播放进度轮询 & 状态兜底 ──
    Timer {
        id: playbackTimer
        // 内嵌引擎有独立的 positionChanged / playbackStateChanged 信号，这里只做低频兜底
        interval: root.usingFfmpeg ? 1000 : 500
        repeat: true
        running: root.playState === "playing" || root.playState === "paused" || root.playState === "loading"
        onTriggered: root.pollPlayback()
    }

    function pollPlayback() {
        if (!root.currentSong) return
        if (root.usingFfmpeg && typeof AudioEngine !== "undefined" && AudioEngine !== null) {
            // 以引擎真实状态兜底：即使错过信号，也能从 loading 恢复为 playing / paused
            var raw = AudioEngine.rawPlaybackState ? Number(AudioEngine.rawPlaybackState()) : -1
            if ((raw === 1 && root.playState !== "playing") || (raw === 2 && root.playState === "playing")) {
                root.handleEnginePlaybackState(raw)
            }
            if (raw === 1 || raw === 2) {
                var durF = root.playDuration > 0 ? root.playDuration : player.durationMs()
                if (durF > 0 && durF !== root.playDuration) root.playDuration = durF
            }
            return
        }
        var st = player.hostPlayState()
        var stateChanged = false
        if (st === 0 && root.playState === "paused") {
            root.playState = "playing"
            root.playStatus = "正在播放"
            stateChanged = true
        } else if (st === 1 && root.playState === "playing") {
            root.playState = "paused"
            root.playStatus = "已暂停"
            stateChanged = true
        }
        if (st === 0 || st === 1) {
            var dur = player.durationMs()
            if (dur > 0 && dur !== root.playDuration) root.playDuration = dur
            var pos = player.positionMs()
            if (pos >= 0) root.applyPlaybackPosition(pos)
        }
        if (stateChanged && root.usingFfmpeg) root.syncMediaSession()
    }

    // 播放进度更新（内嵌引擎 positionChanged 约 250ms 一次；系统播放器由 pollPlayback 驱动）
    function applyPlaybackPosition(ms) {
        var v = Number(ms)
        if (!(v >= 0)) return
        if (v !== root.playPosition) root.playPosition = v
        root.updateLyricAt(v)
    }

    // ── 歌词 ──
    function lyricCacheKeyFor(song) {
        if (!song) return ""
        if (song.isLocal) return "local:" + String(song.localPath || song.path || "")
        var id = (song.id !== undefined && song.id !== null) ? String(song.id) : ""
        if (id !== "") return "id:" + id
        return "name:" + String(song.name || "").trim().toLowerCase()
    }

    function cacheLyrics(key, lines) {
        if (key === "" || !lines || lines.length === 0) return
        if (!root.lyricCache[key]) root.lyricCacheKeys.push(key)
        root.lyricCache[key] = lines
        while (root.lyricCacheKeys.length > 60) {
            var old = root.lyricCacheKeys.shift()
            delete root.lyricCache[old]
        }
    }

    // 清空当前歌词展示（切歌 / 停止时），并同步清掉控制面板的歌词行
    function resetLyrics() {
        root.lyricLines = []
        root.lyricIndex = -1
        root.prevLyricText = ""
        root.currentLyricText = ""
        root.nextLyricText = ""
        root.currentLyricTrans = ""
        root.mediaLyricSent = false
        root.syncMediaLyric(false)
    }

    function loadLyrics(song) {
        root.lyricToken += 1
        var token = root.lyricToken
        root.lyricLoading = false
        root.resetLyrics()
        if (!song) return
        var key = root.lyricCacheKeyFor(song)
        if (key !== "" && root.lyricCache[key] && root.lyricCache[key].length > 0) {
            // 已解析过的歌词直接命中内存缓存（切歌 / 重播零等待）
            root.applyLyricLines(root.lyricCache[key])
            return
        }
        // 本地 .lrc 候选路径（歌曲自带字段 + 下载目录同目录同名 .lrc）
        var paths = []
        var rawPaths = [song.lrcPath, song.localLrcPath,
            song.localPath ? String(song.localPath).replace(/\.[^.\/\\]+$/, ".lrc") : ""]
        for (var i = 0; i < rawPaths.length; ++i) {
            var p = String(rawPaths[i] || "")
            if (p !== "" && paths.indexOf(p) < 0) paths.push(p)
        }
        var canOnline = song.id !== undefined && song.id !== null && !song.isLocal
        if (paths.length > 0) {
            root.lyricLoading = true
            root.tryLocalLyric(song, token, key, paths, 0, canOnline)
        } else if (canOnline) {
            root.fetchOnlineLyrics(song, token, key)
        }
    }

    function tryLocalLyric(song, token, key, paths, idx, canOnline) {
        if (token !== root.lyricToken) return
        if (idx >= paths.length) {
            if (canOnline) root.fetchOnlineLyrics(song, token, key)
            else root.lyricLoading = false
            return
        }
        ApiClient.lyricFile(paths[idx], function(d) {
            if (token !== root.lyricToken) return
            var lines = (d && d.code === 200 && d.lyric) ? Fmt.parseLrc(d.lyric) : []
            if (lines.length > 0) {
                root.lyricLoading = false
                root.cacheLyrics(key, lines)
                root.applyLyricLines(lines)
            } else {
                // 本地歌词缺失 / 只有制作信息行：继续找下一个候选或回退在线歌词
                root.tryLocalLyric(song, token, key, paths, idx + 1, canOnline)
            }
        }, function(e) {
            if (token !== root.lyricToken) return
            root.tryLocalLyric(song, token, key, paths, idx + 1, canOnline)
        })
    }

    function fetchOnlineLyrics(song, token, key) {
        root.lyricLoading = true
        ApiClient.lyric(song.id, function(d) {
            if (token !== root.lyricToken) return
            root.lyricLoading = false
            var raw = (d && d.lrc && d.lrc.lyric) ? d.lrc.lyric : ""
            var transRaw = (d && d.tlyric && d.tlyric.lyric) ? d.tlyric.lyric : ""
            var lines = raw !== "" ? Fmt.parseLyrics(raw, transRaw) : []
            if (lines.length > 0) {
                root.cacheLyrics(key, lines)
                root.applyLyricLines(lines)
            }
        }, function(e) {
            if (token !== root.lyricToken) return
            root.lyricLoading = false
        })
    }

    function applyLyricLines(lines) {
        root.lyricLines = lines || []
        root.lyricIndex = -1
        root.prevLyricText = ""
        root.currentLyricText = ""
        root.nextLyricText = ""
        root.currentLyricTrans = ""
        if (root.lyricLines.length > 0) {
            root.updateLyricAt(root.playPosition)
        } else {
            root.syncMediaLyric(false)
        }
    }

    // 按播放进度定位当前歌词：二分查找，仅在结果变化时更新属性（避免高频轮询引起无效重绘）
    function updateLyricAt(pos) {
        var lines = root.lyricLines
        var n = lines.length
        if (n === 0) return
        var idx = Fmt.lyricIndexAt(lines, pos, 120)
        var cur = idx < 0 ? 0 : idx
        var prevText = idx > 0 ? lines[idx - 1].text : ""
        var curText = lines[cur].text
        var nextText = cur + 1 < n ? lines[cur + 1].text : ""
        var transText = idx >= 0 ? (lines[cur].trans || "") : ""
        if (root.lyricIndex === idx && root.prevLyricText === prevText
                && root.currentLyricText === curText && root.nextLyricText === nextText
                && root.currentLyricTrans === transText) return
        root.lyricIndex = idx
        root.prevLyricText = prevText
        root.currentLyricText = curText
        root.nextLyricText = nextText
        root.currentLyricTrans = transText
        root.syncMediaLyric(false)
    }

    // ── 下载 ──
    property string qualityMode: ""          // "" | "batch" | "song" | "upgrade"
    property var pendingDownloadSong: null
    property bool pendingDownloadLyrics: true
    property string lastDownloadQuality: "standard"

    function qualityLabel(level) {
        return Fmt.levelLabel(level)
    }

    function normalizeQuality(level) {
        return Fmt.normalizeLevel(level)
    }

    function requestBatchDownload() {
        if (!playlistLoader.item) return
        qualityMode = "batch"
        pendingDownloadSong = null
        qualitySheet.title = "选择下载音质"
        qualitySheet.subtitle = playlistLoader.item.playlistName || ""
        qualitySheet.upgradeMode = false
        qualitySheet.fromLevel = ""
        qualitySheet.open(lastDownloadQuality)
    }

    function requestSongDownload(song, withLyrics, upgrade) {
        if (!song) return
        if (root.isLocalSong(song)) {
            root.showToast("本地歌曲无需下载")
            return
        }
        var fromLevel = root.songLevel(song)
        var isUpgrade = upgrade === true
        if (isUpgrade) {
            if (root.ensureSongPath(song) === "") {
                root.showToast("请先下载歌曲")
                return
            }
            if (fromLevel === "") fromLevel = "standard"
            if (Fmt.levelRank(fromLevel) >= 7) {
                root.showToast("已是最高音质")
                return
            }
        }
        qualityMode = isUpgrade ? "upgrade" : "song"
        pendingDownloadSong = song
        pendingDownloadLyrics = withLyrics !== false
        qualitySheet.title = isUpgrade ? "升级音质" : "选择下载音质"
        qualitySheet.subtitle = song.name || ""
        qualitySheet.upgradeMode = isUpgrade
        qualitySheet.fromLevel = isUpgrade ? fromLevel : ""
        qualitySheet.open(isUpgrade ? fromLevel : lastDownloadQuality)
    }

    function onQualitySelected(level) {
        var q = root.normalizeQuality(level)
        var mode = root.qualityMode
        if (mode !== "upgrade") root.lastDownloadQuality = q
        if (qualitySheet.visible) qualitySheet.close()
        qualitySheet.upgradeMode = false
        root.qualityMode = ""
        if (mode === "batch") {
            if (playlistLoader.item && typeof playlistLoader.item.startBatchDownload === "function")
                playlistLoader.item.startBatchDownload(q)
        } else if (mode === "song" || mode === "upgrade") {
            var song = root.pendingDownloadSong
            root.pendingDownloadSong = null
            root.downloadSong(song, mode === "upgrade" ? true : root.pendingDownloadLyrics, q)
        }
    }

    function downloadSong(song, includeLyrics, quality) {
        if (!song) return
        if (root.isLocalSong(song)) {
            root.showToast("本地歌曲无需下载")
            return
        }
        var q = root.normalizeQuality(quality)
        var upgrading = root.ensureSongPath(song) !== ""
        root.lastDownloadQuality = q
        transferBusy = true
        transferProgress = 0
        transferSpeed = 0
        transferPaused = false
        transferLabel = upgrading ? "升级音质" : "下载"
        transferFileName = song.name || ""
        localDownloading = true
        transferStatusTimer.restart()
        ApiClient.download(song.id, song.name, song.artist, true, q, function(d) {
            root.transferBusy = false
            root.transferProgress = 1
            root.transferSpeed = 0
            root.transferPaused = false
            root.localDownloading = false
            var ok = d && d.code === 200
            var lrcPath = d && d.lrcPath ? d.lrcPath : ""
            if (!lrcPath && d && d.path) lrcPath = d.path.replace(/\.[^.]+$/i, ".lrc")
            var newLevel = d && d.level ? Fmt.normalizeLevel(d.level) : q
            var newPath = ok && d && d.path ? d.path : (song.localPath || "")
            var wasUpgraded = ok && d && d.upgraded === true
            var wasExisted = ok && d && d.existed === true
            if (song && ok) {
                var oldPath = song.localPath || ""
                song.downloaded = true
                song.localPath = newPath
                song.localLrcPath = lrcPath
                song.hasLrc = !!(d && d.lrc)
                song.level = newLevel
                if (oldPath !== "" && oldPath !== newPath) {
                    delete root.downloadedLevelsByPath[oldPath]
                    delete root.downloadedPathsByName[String(song.name || "").trim().toLowerCase()]
                }
            }
            if (ok) {
                var sid = String(song.id)
                root.downloadedPaths[sid] = newPath
                root.downloadedPathsByName[String(song.name || "").trim().toLowerCase()] = newPath
                root.downloadedLevels[sid] = newLevel
                root.downloadedLevelsByPath[newPath] = newLevel
                var found = false
                for (var di = 0; di < root.downloadedIds.length; di++) {
                    if (String(root.downloadedIds[di]) === sid) { found = true; break }
                }
                if (!found) root.downloadedIds.push(song.id)
                // 更新已下载文件缓存，供系统播放页切歌后 UI 同步
                var files = root.downloadedFiles.slice(0)
                var replaced = false
                for (var fi = 0; fi < files.length; ++fi) {
                    if (String(files[fi].id) === sid) {
                        files[fi] = {
                            id: sid, name: song.name || files[fi].name,
                            artist: song.artist || files[fi].artist,
                            path: newPath, lrcPath: lrcPath, hasLrc: song.hasLrc,
                            level: newLevel, index: files[fi].index || 0
                        }
                        replaced = true
                        break
                    }
                }
                if (!replaced) {
                    files.push({
                        id: sid, name: song.name || "", artist: song.artist || "",
                        path: newPath, lrcPath: lrcPath, hasLrc: !!song.hasLrc,
                        level: newLevel, index: 0
                    })
                }
                root.downloadedFiles = files
            }
            for (var pi = 0; pi < playlist.length; pi++) {
                if (String(playlist[pi].id) === String(song.id)) {
                    if (ok) {
                        playlist[pi].downloaded = true
                        playlist[pi].localPath = newPath
                        playlist[pi].localLrcPath = lrcPath
                        playlist[pi].hasLrc = !!(d && d.lrc)
                        playlist[pi].level = newLevel
                    }
                    break
                }
            }
            if (currentSong && String(currentSong.id) === String(song.id) && ok) {
                currentSong.downloaded = true
                currentSong.localPath = newPath
                currentSong.localLrcPath = lrcPath
                currentSong.hasLrc = !!(d && d.lrc)
                currentSong.level = newLevel
            }
            root.downloadTick += 1
            var msg
            if (!ok) msg = "下载失败: " + ((d && (d.msg || d.message)) || "")
            else if (wasUpgraded) msg = "已升级音质：" + Fmt.levelLabel(newLevel)
            else if (wasExisted) msg = "已存在：" + Fmt.levelLabel(newLevel)
            else if (song && song.hasLrc) msg = "下载完成：" + Fmt.levelLabel(newLevel) + " + 歌词"
            else msg = "下载完成（" + Fmt.levelLabel(newLevel) + "）"
            transferLabel = ok ? "下载完成" : "下载失败"
            showToast(msg)
            transferStatusTimer.stop()
        }, function(e) {
            transferBusy = false
            transferSpeed = 0
            transferPaused = false
            transferLabel = "下载失败"
            localDownloading = false
            transferStatusTimer.stop()
            showToast("下载错误: " + e)
        })
        if (upgrading) showToast("开始升级音质：" + song.name + " → " + Fmt.levelLabel(q))
        else showToast("开始下载：" + song.name + "（" + Fmt.levelLabel(q) + "，含歌词）")
    }

    function togglePauseDownload() {
        if (root.transferPaused) {
            root.transferPaused = false
            ApiClient.resumeDownload(function(d) {
                root.transferPaused = false
            }, function(e) {
                root.transferPaused = true
                root.showToast("继续下载失败: " + e)
            })
        } else {
            root.transferPaused = true
            ApiClient.pauseDownload(function(d) {
                root.transferPaused = true
            }, function(e) {
                root.transferPaused = false
                root.showToast("暂停失败: " + e)
            })
        }
    }

    function pollTransferStatus() {
        ApiClient.transferStatus(function(d) {
            if (!d || !d.status) return
            var s = d.status
            if (!s.running && s.action === "") {
                if (!root.localDownloading && root.transferBusy) {
                    root.transferBusy = false
                    root.transferProgress = 0
                    root.transferLabel = ""
                }
                return
            }
            root.transferBusy = s.running === true
            root.transferProgress = Math.max(0, Math.min(1, (s.total && s.total > 0) ? s.done / s.total : (s.percent || 0) / 100))
            root.transferSpeed = s.speed || 0
            root.transferPaused = s.paused === true
            root.transferLabel = (s.action === "download" ? (root.transferPaused ? "已暂停" : "下载中") : (s.action === "cache" ? "缓存中" : "处理中"))
            root.transferFileName = s.fileName || root.transferFileName
            if (!s.running && s.finished) {
                transferStatusTimer.stop()
                root.transferBusy = false
                root.transferSpeed = 0
                root.transferPaused = false
                root.transferLabel = "完成"
            }
        }, function() {})
    }

    function showToast(msg) {
        toastText.text = msg
        toast.visible = true
        toastTimer.restart()
    }

    Timer {
        id: transferStatusTimer
        interval: 500
        repeat: true
        onTriggered: root.pollTransferStatus()
    }

    // ── 单曲下载进度卡片（B 站风格，悬浮在页面底部）──
    DownloadBar {
        id: transferProgressBar
        // 播放页自带下载进度胶囊（顶部），不再叠加底部下载条，避免遮挡进度条与控制栏
        visible: root.transferBusy && root.currentPage !== "player"
        x: 8
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 6
        width: parent.width - 16
        height: 50
        z: 70
        title: root.transferPaused ? "已暂停" : (root.transferLabel !== "" ? root.transferLabel : "下载中")
        detail: root.transferFileName !== "" ? root.transferFileName : "正在准备下载…"
        progress: root.transferProgress
        speedText: root.transferPaused ? "已暂停" : Fmt.speed(root.transferSpeed)
        phase: root.transferLabel === "下载失败" ? "error" : (root.transferPaused ? "paused" : "running")
        onTogglePauseClicked: root.togglePauseDownload()
    }

    // ── Toast ──
    Rectangle {
        id: toast
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: 44
        width: Math.min(parent.width - 24, toastText.implicitWidth + 24)
        height: 26
        radius: 13
        color: "#E615161D"
        border.color: Theme.withAlpha(Theme.primary, 0.55)
        border.width: 1
        visible: false
        z: 120

        Text {
            id: toastText
            anchors.centerIn: parent
            width: parent.width - 16
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            color: "white"
            font.pixelSize: Theme.fsCap
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
    }
    Timer { id: toastTimer; interval: 2000; onTriggered: toast.visible = false }

    // ── 全局错误遮罩 ──
    property string globalError: ""
    property var _errorRetryCallback: null
    function showError(msg, retryCallback) {
        root.globalError = msg
        root._errorRetryCallback = retryCallback || null
    }
    function clearError() { root.globalError = ""; root._errorRetryCallback = null }

    ErrorOverlay {
        anchors.fill: parent
        z: 130
        errorMessage: root.globalError
        onRetryClicked: {
            var cb = root._errorRetryCallback
            root.clearError()
            if (cb) cb()
        }
        onDismissed: root.clearError()
    }

    Component.onCompleted: {
        refreshShutdownSupport()
        startBackend()
    }
}
