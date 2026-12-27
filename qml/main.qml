import QtQuick 2.12
import NeteasePlayer 1.0
import "pages" as Pages
import "components"

Rectangle {
    id: root
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.bgPrimary
    clip: true

    signal backButtonClicked()

    // 插件管理器会注入 pluginName
    property string pluginName: ""

    // ── 全局播放器（只负责宿主系统播放器桥接；队列由本文件维护）──
    NeteasePlayer {
        id: player
        onSourceChanged: root.handleSourceChanged()
        onFinished: Qt.callLater(root.handleTrackFinished)
        onErrorOccurred: function(msg) { root.handlePlayerError(msg) }
    }

    // ── 页面路由 ──
    property string currentPage: "home"
    property var pageStack: []
    property bool _animating: false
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
    property bool transferBusy: false
    property real transferProgress: 0
    property string transferLabel: ""
    property string transferFileName: ""
    property bool localDownloading: false

    // ── 播放状态（由本文件统一维护，PlayerPage 只负责展示）──
    property string playState: "idle"        // idle | loading | playing | paused | error
    property string playStatus: "选择一首歌开始播放"
    property real playPosition: 0
    property real playDuration: 0
    property var lyricLines: []
    property int lyricIndex: -1
    property string currentLyricText: ""
    property string nextLyricText: ""
    property int lyricToken: 0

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
        }
        return state
    }

    function restorePageState(page) {
        var state = pageStateCache[page] || {}
        if (page === "playlist") {
            if (state.playlistId !== undefined) playlistId = state.playlistId
            if (state.playlistIdx !== undefined) playlistIdx = state.playlistIdx
        }
    }

    function captureProps(page) {
        if (page === "playlist") return { id: playlistId, idx: playlistIdx }
        return {}
    }

    function applyProps(page, props) {
        if (!props) return
        if (page === "playlist") {
            playlistId = props.id || ""
            playlistIdx = props.idx || 0
        }
    }

    function navigateTo(page, props) {
        if (_animating) return
        var newStack = pageStack.slice(0)
        savePageState(currentPage, capturePageState(currentPage))
        newStack.push({ page: currentPage, props: captureProps(currentPage) })
        pageStack = newStack
        applyProps(page, props || {})
        if (!props || Object.keys(props).length === 0) restorePageState(page)
        _animating = true
        currentPage = page
        if (page === "playlist") {
            Qt.callLater(function() {
                if (playlistLoader.item && root.playlistId)
                    playlistLoader.item.load(root.playlistId)
            })
        }
        pageTransition.restart()
        animGuardTimer.restart()
    }

    function goBack() {
        if (_animating) return
        if (pageStack.length > 0) {
            var newStack = pageStack.slice(0)
            var prev = newStack.pop()
            var prevPage = prev && prev.page ? prev.page : currentPage
            savePageState(currentPage, capturePageState(currentPage))
            if (prev && prev.props) applyProps(prevPage, prev.props)
            restorePageState(prevPage)
            _animating = true
            currentPage = prevPage
            pageStack = newStack
            pageTransitionBack.restart()
            animGuardTimer.restart()
        } else if (currentPage !== "home") {
            savePageState(currentPage, capturePageState(currentPage))
            _animating = true
            currentPage = "home"
            pageTransitionBack.restart()
            animGuardTimer.restart()
        } else {
            backButtonClicked()
        }
    }

    // ── 页面容器（统一转场动画）──
    Item {
        id: pageContainer
        anchors.fill: parent
        opacity: 1
        transform: Translate { id: pageTranslate; x: 0 }

        SequentialAnimation {
            id: pageTransition
            ScriptAction { script: { pageContainer.opacity = 1; pageTranslate.x = 12 } }
            ParallelAnimation {
                NumberAnimation { target: pageContainer; property: "opacity"; from: 0.94; to: 1; duration: 140; easing.type: Easing.OutQuad }
                NumberAnimation { target: pageTranslate; property: "x"; from: 12; to: 0; duration: 140; easing.type: Easing.OutCubic }
            }
            onFinished: root._animating = false
        }

        Timer {
            id: animGuardTimer
            interval: 400
            onTriggered: root._animating = false
        }

        SequentialAnimation {
            id: pageTransitionBack
            ScriptAction { script: { pageContainer.opacity = 1; pageTranslate.x = -12 } }
            ParallelAnimation {
                NumberAnimation { target: pageContainer; property: "opacity"; from: 0.94; to: 1; duration: 140; easing.type: Easing.OutQuad }
                NumberAnimation { target: pageTranslate; property: "x"; from: -12; to: 0; duration: 140; easing.type: Easing.OutCubic }
            }
            onFinished: root._animating = false
        }

        // ── 首页 ──
        Loader {
            id: homeLoader
            active: true
            visible: currentPage === "home"
            anchors.fill: parent
            sourceComponent: Component {
                Pages.HomePage {
                    isLoggedIn: root.isLoggedIn
                    userName: root.userInfo ? root.userInfo.nickname : ""
                    onBackButtonClicked: root.backButtonClicked()
                    onOpenPlaylist: function(id) { root.navigateTo("playlist", { id: id }) }
                    onOpenSearch: root.navigateTo("search")
                    onOpenSearchWithKeyword: function(kw) { root.searchKeyword = kw; root.navigateTo("search") }
                    onOpenLogin: root.navigateTo("user")
                    onOpenUser: root.navigateTo("user")
                    onOpenToplist: function(idx) { root.navigateTo("toplist") }
                    onOpenLocal: root.navigateTo("local")
                    onOpenPersonalFM: root.openPersonalFM()
                    onPlaySong: function(song) { root.playSong(song) }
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
                    onBackClicked: root.goBack()
                    onPlaySong: function(song, contextSongs) { root.playSong(song, contextSongs) }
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
                    onBackClicked: root.goBack()
                    onPlaySong: function(song, contextSongs) { root.playSong(song, contextSongs) }
                    onPlayAll: function(songs) { root.playAll(songs) }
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
                    onOpenPlaylist: function(id, index) { root.navigateTo("playlist", { id: "top_" + id, idx: id }) }
                    onLoaded: function(item) { }
                }
            }
        }

        // ── 播放页 ──
        Loader {
            id: playerLoader
            active: currentPage === "player"
            visible: currentPage === "player"
            anchors.fill: parent
            sourceComponent: Component {
                Pages.PlayerPage {
                    player: root.globalPlayer
                    currentSong: root.currentSong
                    playlist: root.playlist
                    currentIndex: root.currentIndex
                    playState: root.playState
                    statusMessage: root.playStatus
                    positionMs: root.playPosition
                    durationMs: root.playDuration
                    currentLyric: root.currentLyricText
                    nextLyric: root.nextLyricText
                    hasLyrics: root.lyricLines.length > 0
                    pathResolver: root.localPathForSong
                    onBackClicked: root.goBack()
                    onPrevClicked: root.playPrev(false)
                    onNextClicked: root.playNext(false)
                    onPlayPauseClicked: root.togglePlayPause()
                    onReplayClicked: root.playCurrent()
                    onDownloadRequested: function(song, withLyrics) { root.downloadSong(song, withLyrics) }
                    onQueueIndexClicked: function(index) { root.playIndex(index) }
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
                    player: root.globalPlayer
                    onBackClicked: root.goBack()
                    onPlayLocal: function(file, contextSongs) { root.playLocal(file, contextSongs) }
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
                for (var i = 0; i < d.files.length; i++) {
                    if (d.files[i].name && d.files[i].path) {
                        pathsByName[String(d.files[i].name).trim().toLowerCase()] = d.files[i].path
                    }
                    if (d.files[i].id) {
                        ids.push(d.files[i].id)
                        paths[String(d.files[i].id)] = d.files[i].path
                    }
                }
                root.downloadedIds = ids
                root.downloadedPaths = paths
                root.downloadedPathsByName = pathsByName
            }
        }, function(e) { console.log("[download] 加载已下载列表失败:", e) })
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
    // 播放队列（插件歌单顺序，完全由插件控制）
    // ══════════════════════════════════════════════

    function localPathForSong(song) {
        if (!song) return ""
        if (song.localPath && song.localPath !== "") return song.localPath
        if (song.isLocal) return ""
        return root.downloadedPaths[String(song.id)]
                || root.downloadedPathsByName[String(song.name || "").trim().toLowerCase()]
                || ""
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

    function startPlayback() {
        if (!currentSong) return
        var path = ensureSongPath(currentSong)
        if (path === "") {
            root.playState = "idle"
            root.playStatus = "未下载，请先下载歌曲"
            root.showToast("请先下载歌曲")
            return
        }
        loadLyrics(currentSong)
        root.playPosition = 0
        root.playDuration = 0
        root.playState = "loading"
        root.playStatus = "正在打开歌曲..."
        player.play(path)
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

    function playIndex(idx) {
        if (idx < 0 || idx >= playlist.length) return
        currentIndex = idx
        currentSong = playlist[idx]
        startPlayback()
    }

    function playNext(auto) {
        if (playlist.length === 0) return
        var idx = findPlayable(currentIndex, 1, !auto)
        if (idx < 0) {
            if (auto) {
                root.playState = "idle"
                root.playStatus = "本歌单已播放完毕"
                root.showToast("本歌单已播放完毕")
            } else {
                root.showToast("没有可播放的已下载歌曲")
            }
            return
        }
        playIndex(idx)
    }

    function playPrev(auto) {
        if (playlist.length === 0) return
        var idx = findPlayable(currentIndex, -1, true)
        if (idx < 0) {
            root.showToast("没有可播放的已下载歌曲")
            return
        }
        playIndex(idx)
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
        } else if (root.playState === "paused") {
            player.togglePause()
            root.playState = "playing"
            root.playStatus = "正在播放"
        } else {
            startPlayback()
        }
    }

    function handleSourceChanged() {
        root.playState = "playing"
        root.playStatus = "正在播放"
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
        currentIndex = idx
        currentSong = q[idx]
        navigateTo("player")
        startPlayback()
    }

    // ── 播放进度轮询 & 歌词同步 ──
    Timer {
        id: playbackTimer
        interval: 500
        repeat: true
        running: root.playState === "playing" || root.playState === "paused"
        onTriggered: root.pollPlayback()
    }

    function pollPlayback() {
        if (!root.currentSong) return
        var st = player.hostPlayState()
        if (st === 0 && root.playState === "paused") {
            root.playState = "playing"
            root.playStatus = "正在播放"
        } else if (st === 1 && root.playState === "playing") {
            root.playState = "paused"
            root.playStatus = "已暂停"
        }
        if (st === 0 || st === 1) {
            var pos = player.positionMs()
            var dur = player.durationMs()
            if (pos >= 0) root.playPosition = pos
            if (dur > 0) root.playDuration = dur
            root.updateLyricAt(pos)
        }
    }

    // ── 歌词 ──
    function loadLyrics(song) {
        root.lyricToken += 1
        var token = root.lyricToken
        root.lyricLines = []
        root.lyricIndex = -1
        root.currentLyricText = ""
        root.nextLyricText = ""
        if (!song) return
        var lrcPath = song.lrcPath || song.localLrcPath || ""
        if ((!lrcPath || lrcPath === "") && song.localPath)
            lrcPath = String(song.localPath).replace(/\.[^.\/\\]+$/, ".lrc")
        if (lrcPath && lrcPath !== "") {
            ApiClient.lyricFile(lrcPath, function(d) {
                if (token !== root.lyricToken) return
                if (d && d.code === 200 && d.lyric && d.lyric.length > 0) {
                    root.applyLyrics(d.lyric)
                } else if (song.id !== undefined && song.id !== null && !song.isLocal) {
                    root.fetchOnlineLyrics(song, token)
                }
            }, function(e) {
                if (token !== root.lyricToken) return
                if (song.id !== undefined && song.id !== null && !song.isLocal)
                    root.fetchOnlineLyrics(song, token)
            })
        } else if (song.id !== undefined && song.id !== null && !song.isLocal) {
            root.fetchOnlineLyrics(song, token)
        }
    }

    function fetchOnlineLyrics(song, token) {
        ApiClient.lyric(song.id, function(d) {
            if (token !== root.lyricToken) return
            if (d && d.lrc && d.lrc.lyric) root.applyLyrics(d.lrc.lyric)
        }, function(e) {})
    }

    function applyLyrics(raw) {
        var out = []
        var lines = String(raw || "").split("\n")
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i].trim()
            if (line.length === 0) continue
            var m = line.match(/^\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\](.*)$/)
            if (!m) continue
            var text = m[4].trim()
            if (text.length === 0) continue
            var ms = 0
            if (m[3]) {
                ms = parseInt(m[3], 10)
                if (m[3].length === 1) ms *= 100
                else if (m[3].length === 2) ms *= 10
            }
            var t = (parseInt(m[1], 10) * 60 + parseInt(m[2], 10)) * 1000 + ms
            out.push({ time: t, text: text })
        }
        out.sort(function(a, b) { return a.time - b.time })
        root.lyricLines = out
        root.lyricIndex = -1
        if (out.length > 0) root.updateLyricAt(root.playPosition)
    }

    function updateLyricAt(pos) {
        if (root.lyricLines.length === 0) return
        var idx = -1
        for (var i = 0; i < root.lyricLines.length; i++) {
            if (root.lyricLines[i].time <= pos + 150) idx = i
            else break
        }
        root.lyricIndex = idx
        if (idx < 0) {
            root.currentLyricText = root.lyricLines[0].text
            root.nextLyricText = root.lyricLines.length > 1 ? root.lyricLines[1].text : ""
        } else {
            root.currentLyricText = root.lyricLines[idx].text
            root.nextLyricText = (idx + 1 < root.lyricLines.length) ? root.lyricLines[idx + 1].text : ""
        }
    }

    // ── 下载 ──
    function downloadSong(song, includeLyrics) {
        if (!song) return
        transferBusy = true
        transferProgress = 0
        transferLabel = "下载"
        transferFileName = song.name || ""
        localDownloading = true
        transferStatusTimer.restart()
        ApiClient.download(song.id, song.name, song.artist, true, function(d) {
            transferBusy = false
            transferProgress = 1
            transferLabel = "下载完成"
            localDownloading = false
            var ok = d && d.code === 200
            var lrcPath = d && d.lrcPath ? d.lrcPath : ""
            if (!lrcPath && d && d.path) lrcPath = d.path.replace(/\.[^.]+$/i, ".lrc")
            if (song) {
                song.downloaded = ok
                song.localPath = d && d.path ? d.path : ""
                song.localLrcPath = ok ? lrcPath : ""
                song.hasLrc = !!(d && d.lrc)
            }
            if (ok) {
                root.downloadedPaths[String(song.id)] = d.path || song.localPath || ""
                root.downloadedPathsByName[String(song.name || "").trim().toLowerCase()] = d.path || song.localPath || ""
                var found = false
                for (var di = 0; di < root.downloadedIds.length; di++) {
                    if (root.downloadedIds[di] == song.id) { found = true; break }
                }
                if (!found) root.downloadedIds.push(song.id)
            }
            for (var pi = 0; pi < playlist.length; pi++) {
                if (playlist[pi].id == song.id) {
                    playlist[pi].downloaded = ok
                    playlist[pi].localPath = song.localPath
                    playlist[pi].localLrcPath = song.localLrcPath
                    break
                }
            }
            if (currentSong && currentSong.id == song.id) {
                currentSong.downloaded = ok
                currentSong.localPath = song.localPath
                currentSong.localLrcPath = song.localLrcPath
            }
            var msg
            if (!ok) msg = "下载失败: " + ((d && (d.msg || d.message)) || "")
            else if (song && song.hasLrc) msg = "下载完成：歌曲 + 歌词"
            else msg = "下载完成（暂无歌词）"
            showToast(msg)
            transferStatusTimer.stop()
        }, function(e) {
            transferBusy = false
            transferLabel = "下载失败"
            localDownloading = false
            transferStatusTimer.stop()
            showToast("下载错误: " + e)
        })
        showToast("开始下载：" + song.name + "（含歌词）")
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
            root.transferLabel = (s.action === "download" ? "下载中" : (s.action === "cache" ? "缓存中" : "处理中"))
            root.transferFileName = s.fileName || root.transferFileName
            if (!s.running && s.finished) {
                transferStatusTimer.stop()
                root.transferBusy = false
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

    // ── 底部下载进度条（悬浮在底部导航上方，不遮挡点击）──
    Rectangle {
        id: transferProgressBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.tabBarHeight + 6
        height: root.transferBusy ? 22 : 0
        visible: root.transferBusy
        color: Theme.withAlpha(Theme.bgSecondary, 0.96)
        border.color: Theme.redLine
        border.width: 1
        clip: true
        z: 20

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: parent.width * root.transferProgress
            color: Theme.withAlpha(Theme.primary, 0.45)
        }

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: root.transferLabel + (root.transferFileName ? (" · " + root.transferFileName) : "")
            color: Theme.textPrimary
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
            elide: Text.ElideRight
            width: parent.width - 68
        }

        Text {
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: Math.round(root.transferProgress * 100) + "%"
            color: Theme.textPrimary
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
        }
    }

    // ── Toast ──
    Rectangle {
        id: toast
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: 48
        width: Math.min(parent.width - 24, toastText.implicitWidth + 24)
        height: 26
        radius: 13
        color: "#E615161D"
        border.color: Theme.withAlpha(Theme.primary, 0.55)
        border.width: 1
        visible: false

        Text {
            id: toastText
            anchors.centerIn: parent
            width: parent.width - 16
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            color: "white"
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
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
        errorMessage: root.globalError
        onRetryClicked: {
            var cb = root._errorRetryCallback
            root.clearError()
            if (cb) cb()
        }
        onDismissed: root.clearError()
    }

    Component.onCompleted: startBackend()
}
