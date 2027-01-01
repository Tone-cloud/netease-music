import QtQuick 2.15
import "../components"
import "../components/Format.js" as Fmt
import "../components/HotSearch.js" as HotSearch

// 搜索页：返回 / 输入胶囊 / 搜索按钮；单曲·歌单·歌手·专辑分段结果；热门搜索动态获取。
Rectangle {
    id: searchPage
    objectName: "search"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.cBg
    clip: true

    signal backClicked()
    signal playSong(var song, var contextSongs)
    signal openPlaylist(string id)
    signal openComments(string songId, string songName)
    signal toastMessage(string msg)

    property bool isLoggedIn: false
    property var userId: ""
    property var currentSong: null

    property string keyword: ""
    property int activeTab: 0               // 0单曲 1歌单 2歌手 3专辑
    property bool searching: false
    property bool hasSearched: false
    property var searchResults: []          // 单曲结果（兼容旧引用）
    property var playlistResults: []
    property var artistResults: []
    property var albumResults: []
    property var searchHistory: []
    property var likedMap: ({})
    property var countMap: ({})
    property var hotKeywords: []
    property bool hotLoading: false
    property int searchToken: 0
    property string searchError: ""
    property bool imagesActive: true

    readonly property var tabLabels: ["单曲", "歌单", "歌手", "专辑"]
    readonly property var tabTypes: [1, 1000, 100, 10]

    function deferImages() {
        imageResumeTimer.stop()
        searchPage.imagesActive = false
    }

    function resumeImagesSoon() {
        imageResumeTimer.restart()
    }

    Timer {
        id: imageResumeTimer
        interval: 130
        onTriggered: searchPage.imagesActive = true
    }

    Component.onCompleted: {
        loadHot()
        loadHistory()
        loadLiked()
    }
    onUserIdChanged: loadLiked()
    onIsLoggedInChanged: loadLiked()

    // 热门搜索：优先取网易云实时热词，失败或为空时回退 HotSearch.js 数据源
    function loadHot() {
        if (searchPage.hotLoading) return
        searchPage.hotLoading = true
        ApiClient.searchHot(function(d) {
            searchPage.hotLoading = false
            var out = []
            var hots = d && d.result && d.result.hots ? d.result.hots : []
            for (var i = 0; i < hots.length && out.length < 10; ++i) {
                var w = hots[i] ? (hots[i].searchWord || hots[i].first || "") : ""
                w = String(w).trim()
                if (w.length > 0) out.push(w)
            }
            searchPage.hotKeywords = out.length > 0 ? out : HotSearch.keywords()
        }, function(e) {
            searchPage.hotLoading = false
            searchPage.hotKeywords = HotSearch.keywords()
        })
    }

    function loadHistory() {
        ApiClient.getSearchHistory(function(d) {
            if (d && d.code === 200 && d.history) searchPage.searchHistory = d.history
        }, null)
    }

    function loadLiked() {
        if (!searchPage.isLoggedIn || searchPage.userId === "" || searchPage.userId === undefined || searchPage.userId === null) {
            searchPage.likedMap = ({})
            return
        }
        ApiClient.likeList(searchPage.userId, function(d) {
            if (d && d.code === 200 && d.ids) {
                var map = {}
                for (var i = 0; i < d.ids.length; ++i) map[String(d.ids[i])] = true
                searchPage.likedMap = map
            }
        }, function(e) {})
    }

    function fmtCount(n) { return Fmt.count(n, "评论") }

    function fmtPlayCount(n) {
        var s = Fmt.count(n)
        return s === "" ? "" : s + "播放"
    }

    function addHistory(kw) {
        if (!kw) return
        ApiClient.addSearchHistory(kw, function(d) {
            if (d && d.code === 200 && d.history) searchPage.searchHistory = d.history
        }, null)
    }

    function mapSong(s) { return Fmt.parseSong(s) }

    function runSearch() {
        var kw = searchPage.keyword.trim()
        if (!kw) return
        var token = ++searchPage.searchToken
        var tab = searchPage.activeTab
        searchPage.searching = true
        searchPage.searchError = ""
        searchPage.hasSearched = true
        searchPage.imagesActive = true
        ApiClient.searchType(kw, searchPage.tabTypes[tab], 30, 0, function(d) {
            if (token !== searchPage.searchToken) return
            searchPage.searching = false
            if (!d || d.code !== 200) {
                searchPage.searchError = (d && (d.msg || d.message)) || "搜索失败"
                return
            }
            var r = d.result || {}
            if (tab === 0) {
                var list = []
                var songs = r.songs || []
                for (var i = 0; i < Math.min(songs.length, 30); ++i) list.push(searchPage.mapSong(songs[i]))
                searchPage.searchResults = list
                searchPage.loadCommentCounts(list)
            } else if (tab === 1) {
                var pls = []
                var rawP = r.playlists || []
                for (var j = 0; j < Math.min(rawP.length, 30); ++j) {
                    var p = rawP[j]
                    pls.push({
                        id: p.id, name: p.name || "歌单", cover: p.coverImgUrl || p.picUrl || "",
                        playCount: p.playCount || p.playcount || 0, trackCount: p.trackCount || 0,
                        creator: p.creator ? (p.creator.nickname || "") : ""
                    })
                }
                searchPage.playlistResults = pls
            } else if (tab === 2) {
                var arts = []
                var rawA = r.artists || []
                for (var k = 0; k < Math.min(rawA.length, 30); ++k) {
                    var a = rawA[k]
                    arts.push({
                        id: a.id, name: a.name || "歌手", alias: a.alias ? a.alias.join(" / ") : "",
                        cover: a.img1v1Url || a.picUrl || "", albumSize: a.albumSize || 0,
                        fans: a.fans || 0
                    })
                }
                searchPage.artistResults = arts
            } else {
                var albs = []
                var rawAl = r.albums || []
                for (var m = 0; m < Math.min(rawAl.length, 30); ++m) {
                    var al = rawAl[m]
                    var anames = []
                    var aar = al.artists || al.ar || []
                    for (var n = 0; n < aar.length; ++n) if (aar[n] && aar[n].name) anames.push(aar[n].name)
                    albs.push({
                        id: al.id, name: al.name || "专辑", cover: al.picUrl || "",
                        artist: anames.join(" / ") || "未知歌手", size: al.size || 0
                    })
                }
                searchPage.albumResults = albs
            }
        }, function(e) {
            if (token !== searchPage.searchToken) return
            searchPage.searching = false
            searchPage.searchError = String(e || "搜索失败")
        })
    }

    function loadCommentCounts(songs) {
        if (!songs || songs.length === 0) return
        var ids = []
        for (var i = 0; i < Math.min(songs.length, 12); ++i) ids.push(String(songs[i].id))
        ApiClient.commentCounts(ids.join(","), function(d) {
            if (d && d.code === 200) {
                var map = {}
                for (var key in d) {
                    if (key !== "code" && key !== "msg") map[key] = d[key]
                }
                searchPage.countMap = map
            }
        }, function(e) {})
    }

    function doSearch() {
        var kw = searchPage.keyword.trim()
        if (!kw) return
        searchPage.searchToken = searchPage.searchToken + 1
        searchPage.searchResults = []
        searchPage.playlistResults = []
        searchPage.artistResults = []
        searchPage.albumResults = []
        searchPage.countMap = ({})
        searchPage.hasSearched = false
        searchPage.addHistory(kw)
        searchPage.runSearch()
    }

    function switchTab(idx) {
        if (searchPage.activeTab === idx) return
        searchPage.activeTab = idx
        var kw = searchPage.keyword.trim()
        if (kw.length === 0) return
        var empty = false
        if (idx === 0) empty = searchPage.searchResults.length === 0
        else if (idx === 1) empty = searchPage.playlistResults.length === 0
        else if (idx === 2) empty = searchPage.artistResults.length === 0
        else empty = searchPage.albumResults.length === 0
        if (empty) searchPage.runSearch()
    }

    function searchByKeyword(kw) {
        kw = String(kw || "").trim()
        if (!kw) return
        searchPage.keyword = kw
        searchPage.doSearch()
    }

    function toggleLike(song) {
        if (!searchPage.isLoggedIn) {
            searchPage.toastMessage("请先登录后再喜欢歌曲")
            return
        }
        var key = String(song.id)
        var next = !(searchPage.likedMap[key] === true)
        var map = {}
        for (var k in searchPage.likedMap) map[k] = searchPage.likedMap[k]
        if (next) map[key] = true
        else delete map[key]
        searchPage.likedMap = map
        ApiClient.like(song.id, next, function(d) {
            if (d && d.code === 200) {
                searchPage.toastMessage(next ? "已喜欢：" + song.name : "已取消喜欢")
            } else {
                searchPage.loadLiked()
                searchPage.toastMessage("操作失败，请稍后重试")
            }
        }, function(e) {
            searchPage.loadLiked()
            searchPage.toastMessage("操作失败：" + e)
        })
    }

    function openSongComments(song) {
        if (!song) return
        searchPage.openComments(String(song.id), song.name || "")
    }

    VirtualKeyboardInput {
        id: searchKeyboard
        onAccepted: function(content) {
            var kw = String(content || "").trim()
            if (kw.length > 0) searchPage.searchByKeyword(kw)
        }
    }

    // 背景
    Image {
        anchors.fill: parent
        source: Theme.bgSource(0)
        sourceSize.width: 320; sourceSize.height: 170
        smooth: false
    }

    // ── 顶栏（Bili 紧凑规格：28px）──
    Rectangle {
        id: backBtn
        x: 4; y: 2; width: 30; height: 24; radius: 12
        color: backMouse.pressed ? Theme.withAlpha(Theme.primary, 0.20) : Theme.bgSecondary
        border.width: 1; border.color: backMouse.pressed ? Theme.primary : Theme.border
        scale: backMouse.pressed ? 0.93 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        AppIcon { anchors.centerIn: parent; size: 14; name: "chevron-left"; color: Theme.cText }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            anchors.margins: -4
            onClicked: searchPage.backClicked()
        }
    }

    Rectangle {
        id: inputPill
        x: 38; y: 2; width: 218; height: 24; radius: 12
        color: inputMouse.pressed ? Theme.cSurface3 : Theme.bgSecondary
        border.width: 1; border.color: inputMouse.pressed ? Theme.cBorderHi : Theme.border

        Row {
            x: 9
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5
            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 12; name: "search"; color: Theme.cSub }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 184
                text: searchPage.keyword.length > 0 ? searchPage.keyword : "搜索歌曲、歌手、歌单"
                color: searchPage.keyword.length > 0 ? Theme.cText : Theme.cOff
                font.pixelSize: Theme.fsBody
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
        MouseArea {
            id: inputMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: searchKeyboard.open(searchPage.keyword)
        }
    }

    Rectangle {
        id: searchBtn
        x: 260; y: 2; width: 54; height: 24; radius: 12
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "#F25F55" }
            GradientStop { position: 1.0; color: "#D13A32" }
        }
        scale: searchMouse.pressed ? 0.94 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.animFast } }
        Text {
            anchors.centerIn: parent
            text: "搜索"
            color: "#FFFFFF"
            font.pixelSize: Theme.fsSub
            font.weight: Font.Medium
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
        MouseArea {
            id: searchMouse
            anchors.fill: parent
            anchors.margins: -4
            onClicked: {
                if (searchPage.keyword.trim().length > 0) searchPage.doSearch()
                else searchKeyboard.open("")
            }
        }
    }

    // ── 分段切换（Bili 分段控件风格）──
    Rectangle {
        x: 8; y: 30; width: 304; height: 24; radius: 12
        color: "#111218"; border.width: 1; border.color: Theme.border
        Repeater {
            model: searchPage.tabLabels
            Rectangle {
                x: 2 + index * 75; y: 2
                width: 75; height: 20; radius: 10
                color: searchPage.activeTab === index ? Theme.cRed : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: modelData
                    color: searchPage.activeTab === index ? "#FFFFFF" : Theme.cSub
                    font.pixelSize: Theme.fsSub
                    font.weight: searchPage.activeTab === index ? Font.Medium : Font.Normal
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: searchPage.switchTab(index)
                }
            }
        }
    }

    // ── 未搜索：热门搜索 + 搜索历史 ──
    Flickable {
        id: discoverArea
        anchors.top: parent.top
        anchors.topMargin: 58
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2
        visible: !searchPage.hasSearched
        clip: true
        contentWidth: width
        contentHeight: discoverCol.height + 8
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: discoverCol
            x: 10
            y: 0
            width: parent.width - 20
            spacing: 8

            Row {
                spacing: 6
                Rectangle { width: 3; height: 12; radius: 1.5; color: Theme.cRed; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "热门搜索"
                    color: Theme.cBright
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.DemiBold
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: searchPage.hotLoading
                    text: "更新中…"
                    color: Theme.cOff
                    font.pixelSize: Theme.fsCap
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }
            Flow {
                width: parent.width
                spacing: 6
                Repeater {
                    model: searchPage.hotKeywords
                    Rectangle {
                        width: hotRow.width + 18; height: 24; radius: 12
                        color: hotMouse.pressed ? Theme.cSurface2 : Theme.cSurface
                        border.width: 1
                        border.color: index < 3 ? Theme.cRedLine : Theme.cBorder
                        Row {
                            id: hotRow
                            anchors.centerIn: parent
                            spacing: 4
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: index + 1
                                color: index === 0 ? Theme.cRedSoft : (index < 3 ? Theme.cGold : Theme.cOff)
                                font.pixelSize: Theme.fsCap
                                font.weight: Font.Bold
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData
                                color: index < 3 ? Theme.cRedSoft : Theme.cText
                                font.pixelSize: Theme.fsSub
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                        }
                        MouseArea {
                            id: hotMouse
                            anchors.fill: parent
                            onClicked: searchPage.searchByKeyword(modelData)
                        }
                    }
                }
            }

            Row {
                visible: searchPage.searchHistory.length > 0
                spacing: 6
                Rectangle { width: 3; height: 12; radius: 1.5; color: Theme.cRed; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "搜索历史"
                    color: Theme.cBright
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.DemiBold
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                Item { width: 178; height: 1 }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "清空"
                    color: Theme.cRedSoft
                    font.pixelSize: Theme.fsCap
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        onClicked: ApiClient.clearSearchHistory(function(d) {
                            if (d && d.code === 200) searchPage.searchHistory = []
                        })
                    }
                }
            }
            Flow {
                visible: searchPage.searchHistory.length > 0
                width: parent.width
                spacing: 6
                Repeater {
                    model: searchPage.searchHistory
                    Rectangle {
                        width: histTxt.width + 18; height: 24; radius: 12
                        color: histMouse.pressed ? Theme.cSurface2 : "transparent"
                        border.width: 1; border.color: Theme.cBorder
                        Text {
                            id: histTxt
                            anchors.centerIn: parent
                            text: modelData
                            color: Theme.cSub
                            font.pixelSize: Theme.fsSub
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                        }
                        MouseArea {
                            id: histMouse
                            anchors.fill: parent
                            onClicked: searchPage.searchByKeyword(modelData)
                        }
                    }
                }
            }
        }
    }

    // ── 单曲结果 ──
    ListView {
        id: songList
        anchors.top: parent.top
        anchors.topMargin: 58
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2
        clip: true
        visible: searchPage.hasSearched && searchPage.activeTab === 0
        model: searchPage.searchResults
        cacheBuffer: 120
        reuseItems: true
        spacing: 2
        boundsBehavior: Flickable.StopAtBounds

        header: Item { width: 1; height: 0 }
        footer: Item { width: 1; height: 6 }

        delegate: Rectangle {
            id: songRow
            x: 6
            width: songList.width - 12
            height: 38
            radius: 9
            color: songRow.isPlaying ? Theme.cRedTint : (rowMouse.pressed ? Theme.cSurface : "transparent")
            border.width: songRow.isPlaying ? 1 : 0
            border.color: Theme.cRedLine

            readonly property bool isPlaying: songRow.songId !== "" && songRow.songId !== undefined
                                            && searchPage.currentSong !== null
                                            && String(searchPage.currentSong.id) === String(songRow.songId)
            readonly property var songId: modelData.id
            readonly property bool liked: searchPage.likedMap[String(modelData.id)] === true
            readonly property int commentTotal: Number(searchPage.countMap[String(modelData.id)] || 0)

            // 序号 / 播放中跳动均衡器
            Text {
                visible: !songRow.isPlaying
                x: 6; y: 0; width: 16; height: 38
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter
                text: index + 1
                color: Theme.cOff
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            Row {
                visible: songRow.isPlaying
                x: 10; y: 14
                spacing: 2
                Rectangle { width: 2; height: 6; radius: 1; color: Theme.cRed }
                Rectangle { y: -3; width: 2; height: 12; radius: 1; color: Theme.cRed }
                Rectangle { y: -1; width: 2; height: 9; radius: 1; color: Theme.cRed }
            }

            Text {
                id: songTitle
                x: 28; y: 4
                width: 166 - (vipBadge.visible ? 28 : 0)
                text: modelData.name || "未知歌曲"
                color: songRow.isPlaying ? Theme.cRedSoft : Theme.cBright
                font.pixelSize: Theme.fsBody
                font.weight: Font.Medium
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Rectangle {
                id: vipBadge
                visible: modelData.vip === true
                anchors.left: songTitle.right
                anchors.leftMargin: 4
                y: 6
                width: 22; height: 12; radius: 3
                color: Theme.cGoldBg; border.width: 1; border.color: Theme.cGoldLine
                Text {
                    anchors.centerIn: parent
                    text: "VIP"
                    color: Theme.cGold
                    font.pixelSize: 7
                    font.weight: Font.Bold
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }
            Text {
                x: 28; y: 21
                width: 166
                text: (modelData.artist || "未知歌手") + (modelData.album ? " · " + modelData.album : "")
                color: Theme.cSub
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            // 红心胶囊
            Rectangle {
                x: 194; y: 7; width: 30; height: 24; radius: 12
                color: songRow.liked ? Theme.cRedTint : Theme.cSurface2
                border.width: 1
                border.color: songRow.liked ? Theme.cRedLine : Theme.cBorder
                AppIcon {
                    anchors.centerIn: parent
                    size: 13; name: "heart"
                    color: songRow.liked ? Theme.cRed : Theme.cSub
                    filled: songRow.liked
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -3
                    onClicked: searchPage.toggleLike(modelData)
                }
            }

            // 评论数胶囊
            Rectangle {
                x: 228; y: 7; width: 64; height: 24; radius: 12
                color: Theme.cSurface2
                border.width: 1; border.color: Theme.cBorder
                Row {
                    anchors.centerIn: parent
                    spacing: 3
                    AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 11; name: "message"; color: Theme.cSub }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: searchPage.fmtCount(songRow.commentTotal)
                        color: Theme.cText
                        font.pixelSize: Theme.fsCap
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -3
                    onClicked: searchPage.openSongComments(modelData)
                }
            }

            // 整行点击播放（放在按钮之下）
            MouseArea {
                id: rowMouse
                z: -1
                anchors.fill: parent
                onClicked: searchPage.playSong(modelData, searchPage.searchResults)
            }
        }
    }

    // ── 歌单结果 ──
    ListView {
        id: playlistList
        anchors.top: parent.top
        anchors.topMargin: 58
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2
        clip: true
        visible: searchPage.hasSearched && searchPage.activeTab === 1
        model: searchPage.playlistResults
        cacheBuffer: 120
        reuseItems: true
        spacing: 2
        boundsBehavior: Flickable.StopAtBounds

        onMovementStarted: searchPage.deferImages()
        onFlickStarted: searchPage.deferImages()
        onMovementEnded: searchPage.resumeImagesSoon()
        onFlickEnded: searchPage.resumeImagesSoon()
        header: Item { width: 1; height: 0 }
        delegate: Rectangle {
            x: 6; width: playlistList.width - 12; height: 48; radius: 10
            readonly property bool nearViewport: y + height >= playlistList.contentY - 40
                                                && y <= playlistList.contentY + playlistList.height + 40
            color: plMouse.pressed ? Theme.cSurface2 : Theme.bgSecondary
            CoverArt {
                x: 8; y: 6; width: 36; height: 36; radius: 9
                active: searchPage.imagesActive && nearViewport
                source: modelData.cover || ""
                fallbackA: "#3B7BB8"; fallbackB: "#1B2A44"
            }
            Text {
                x: 52; y: 7; width: parent.width - 52 - 24
                text: modelData.name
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
                x: 52; y: 24; width: parent.width - 52 - 24
                text: searchPage.fmtPlayCount(modelData.playCount)
                      + (modelData.trackCount > 0 ? (modelData.playCount > 0 ? " · " : "") + modelData.trackCount + " 首" : "")
                      + (modelData.creator ? " · by " + modelData.creator : "")
                color: Theme.cOff
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            AppIcon {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 8
                size: 12; name: "chevron-right"; color: Theme.cOff
            }
            MouseArea {
                id: plMouse
                anchors.fill: parent
                onClicked: searchPage.openPlaylist(String(modelData.id))
            }
        }
    }

    // ── 歌手结果 ──
    ListView {
        id: artistList
        anchors.top: parent.top
        anchors.topMargin: 58
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2
        clip: true
        visible: searchPage.hasSearched && searchPage.activeTab === 2
        model: searchPage.artistResults
        cacheBuffer: 120
        reuseItems: true
        spacing: 2
        boundsBehavior: Flickable.StopAtBounds

        onMovementStarted: searchPage.deferImages()
        onFlickStarted: searchPage.deferImages()
        onMovementEnded: searchPage.resumeImagesSoon()
        onFlickEnded: searchPage.resumeImagesSoon()
        header: Item { width: 1; height: 0 }
        delegate: Rectangle {
            x: 6; width: artistList.width - 12; height: 48; radius: 10
            readonly property bool nearViewport: y + height >= artistList.contentY - 40
                                                && y <= artistList.contentY + artistList.height + 40
            color: arMouse.pressed ? Theme.cSurface2 : Theme.bgSecondary
            CoverArt {
                x: 8; y: 6; width: 36; height: 36; circular: true; radius: 18
                active: searchPage.imagesActive && nearViewport
                source: modelData.cover || ""
                fallbackA: "#7B62B8"; fallbackB: "#3B2F7A"
            }
            Text {
                x: 52; y: 7; width: parent.width - 52 - 24
                text: modelData.name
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
                x: 52; y: 24; width: parent.width - 52 - 24
                text: (modelData.alias ? modelData.alias + " · " : "")
                      + (modelData.albumSize > 0 ? modelData.albumSize + " 张专辑" : "歌手")
                      + " · 点击查看歌曲"
                color: Theme.cOff
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            MouseArea {
                id: arMouse
                anchors.fill: parent
                onClicked: {
                    searchPage.activeTab = 0
                    searchPage.searchByKeyword(modelData.name)
                }
            }
        }
    }

    // ── 专辑结果 ──
    ListView {
        id: albumList
        anchors.top: parent.top
        anchors.topMargin: 58
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2
        clip: true
        visible: searchPage.hasSearched && searchPage.activeTab === 3
        model: searchPage.albumResults
        cacheBuffer: 120
        reuseItems: true
        spacing: 2
        boundsBehavior: Flickable.StopAtBounds

        onMovementStarted: searchPage.deferImages()
        onFlickStarted: searchPage.deferImages()
        onMovementEnded: searchPage.resumeImagesSoon()
        onFlickEnded: searchPage.resumeImagesSoon()
        header: Item { width: 1; height: 0 }
        delegate: Rectangle {
            x: 6; width: albumList.width - 12; height: 48; radius: 10
            readonly property bool nearViewport: y + height >= albumList.contentY - 40
                                                && y <= albumList.contentY + albumList.height + 40
            color: alMouse.pressed ? Theme.cSurface2 : Theme.bgSecondary
            CoverArt {
                x: 8; y: 6; width: 36; height: 36; radius: 9
                active: searchPage.imagesActive && nearViewport
                source: modelData.cover || ""
                fallbackA: "#BE6038"; fallbackB: "#3E2419"
            }
            Text {
                x: 52; y: 7; width: parent.width - 52 - 24
                text: modelData.name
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
                x: 52; y: 24; width: parent.width - 52 - 24
                text: modelData.artist + (modelData.size > 0 ? " · " + modelData.size + " 首" : "")
                color: Theme.cOff
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            AppIcon {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 8
                size: 12; name: "chevron-right"; color: Theme.cOff
            }
            MouseArea {
                id: alMouse
                anchors.fill: parent
                onClicked: searchPage.openPlaylist("album_" + String(modelData.id))
            }
        }
    }

    // ── 搜索中 / 空结果 / 失败 ──
    ListSkeleton {
        x: 8; y: 58
        width: parent.width - 16
        height: 112
        variant: "song"
        count: 3
        visible: searchPage.searching && searchPage.activeTab === 0
    }
    Text {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -8
        visible: searchPage.searching && searchPage.activeTab !== 0
        text: "正在搜索…"
        color: Theme.cOff
        font.pixelSize: Theme.fsBody
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
    }
    Text {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -8
        width: parent.width - 40
        horizontalAlignment: Text.AlignHCenter
        visible: !searchPage.searching && searchPage.hasSearched
                 && ((searchPage.activeTab === 0 && searchPage.searchResults.length === 0)
                     || (searchPage.activeTab === 1 && searchPage.playlistResults.length === 0)
                     || (searchPage.activeTab === 2 && searchPage.artistResults.length === 0)
                     || (searchPage.activeTab === 3 && searchPage.albumResults.length === 0))
        text: searchPage.searchError !== "" ? searchPage.searchError : "没有找到相关结果，换个关键词试试"
        color: Theme.cOff
        font.pixelSize: Theme.fsBody
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
        wrapMode: Text.Wrap
    }
}
