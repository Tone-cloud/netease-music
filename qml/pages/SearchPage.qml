import QtQuick 2.12
import "../components"

// 搜索页：返回 / 输入胶囊 / 搜索；单曲·歌单·歌手·专辑分段结果；红心与评论数；底部 Mini 播放栏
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
    signal openPlayer()
    signal prevClicked()
    signal nextClicked()
    signal playPauseClicked()
    signal queueClicked()
    signal toastMessage(string msg)

    property bool isLoggedIn: false
    property var userId: ""
    property var currentSong: null
    property string playState: "idle"
    property real progress: 0.0
    property int playlistLength: 0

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
    property int searchToken: 0
    property string searchError: ""

    readonly property var hotKeywords: ["周杰伦", "晴天", "薛之谦", "林俊杰", "陈奕迅", "告五人", "孤勇者", "起风了"]
    readonly property var tabLabels: ["单曲", "歌单", "歌手", "专辑"]
    readonly property var tabTypes: [1, 1000, 100, 10]

    Component.onCompleted: {
        loadHistory()
        loadLiked()
    }
    onUserIdChanged: loadLiked()
    onIsLoggedInChanged: loadLiked()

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

    function fmtCount(n) {
        var v = Number(n || 0)
        if (v <= 0) return "评论"
        if (v >= 100000000) return (v / 100000000).toFixed(1) + "亿"
        if (v >= 10000) {
            var s = (v / 10000).toFixed(1)
            if (s.charAt(s.length - 1) === "0") s = s.substring(0, s.length - 2)
            return s + "万"
        }
        return String(v)
    }

    function fmtPlayCount(n) {
        var v = Number(n || 0)
        if (v <= 0) return ""
        if (v >= 100000000) return (v / 100000000).toFixed(1) + "亿播放"
        if (v >= 10000) return (v / 10000).toFixed(v >= 100000 ? 0 : 1) + "万播放"
        return v + "播放"
    }

    function addHistory(kw) {
        if (!kw) return
        ApiClient.addSearchHistory(kw, function(d) {
            if (d && d.code === 200 && d.history) searchPage.searchHistory = d.history
        }, null)
    }

    function mapSong(s) {
        var names = []
        var artistList = s.ar || s.artists || []
        for (var i = 0; i < artistList.length; ++i) {
            if (artistList[i] && artistList[i].name) names.push(artistList[i].name)
        }
        var al = s.al || s.album || {}
        return {
            id: s.id,
            name: s.name || "",
            artist: names.join(" / ") || "未知歌手",
            album: al.name || "",
            cover: al.picUrl || "",
            duration: s.dt || s.duration || 0,
            vip: s.fee === 1 || s.fee === 4 || s.payed === 1 && s.fee === 1,
            sq: !!(s.sq || s.h || s.high),
            localPath: ""
        }
    }

    function runSearch() {
        var kw = searchPage.keyword.trim()
        if (!kw) return
        var token = ++searchPage.searchToken
        var tab = searchPage.activeTab
        searchPage.searching = true
        searchPage.searchError = ""
        searchPage.hasSearched = true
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
        smooth: true
    }

    // ── 顶栏 ──
    Rectangle {
        id: backBtn
        x: 5; y: 2; width: 24; height: 20; radius: 10
        color: backMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: Theme.cBorder
        AppIcon { anchors.centerIn: parent; size: 12; name: "chevron-left"; color: Theme.cText }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: searchPage.backClicked()
        }
    }

    Rectangle {
        id: inputPill
        x: 34; y: 2; width: 236; height: 20; radius: 10
        color: inputMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: inputMouse.pressed ? Theme.cBorderHi : Theme.cBorder

        Row {
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 10; name: "search"; color: Theme.cSub }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 200
                text: searchPage.keyword.length > 0 ? searchPage.keyword : "搜索歌曲、歌手"
                color: searchPage.keyword.length > 0 ? Theme.cText : Theme.cOff
                font.pixelSize: 10
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
        MouseArea {
            id: inputMouse
            anchors.fill: parent
            onClicked: searchKeyboard.open(searchPage.keyword)
        }
    }

    Rectangle {
        id: searchBtn
        x: 276; y: 2; width: 39; height: 20; radius: 10
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "#F05A50" }
            GradientStop { position: 1.0; color: "#C7362E" }
        }
        scale: searchMouse.pressed ? 0.94 : 1.0
        Behavior on scale { NumberAnimation { duration: 80 } }
        Text {
            anchors.centerIn: parent
            text: "搜索"
            color: "#FFFFFF"
            font.pixelSize: 9
            font.weight: Font.Medium
            font.family: Theme.fontFamily
        }
        MouseArea {
            id: searchMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: {
                if (searchPage.keyword.trim().length > 0) searchPage.doSearch()
                else searchKeyboard.open("")
            }
        }
    }

    // ── 分段切换 ──
    Rectangle {
        x: 8; y: 27; width: 304; height: 18; radius: 9
        color: "#11131A"; border.width: 1; border.color: "#232733"
        Repeater {
            model: searchPage.tabLabels
            Rectangle {
                x: 1 + index * 75.5; y: 1
                width: 74.5; height: 16; radius: 8
                color: searchPage.activeTab === index ? Theme.cRed : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: modelData
                    color: searchPage.activeTab === index ? "#FFFFFF" : Theme.cSub
                    font.pixelSize: 9
                    font.weight: searchPage.activeTab === index ? Font.Medium : Font.Normal
                    font.family: Theme.fontFamily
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
        anchors.topMargin: 48
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 30
        visible: !searchPage.hasSearched
        clip: true
        contentWidth: width
        contentHeight: discoverCol.height + 8
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: discoverCol
            x: 8
            y: 2
            width: parent.width - 16
            spacing: 6

            Row {
                spacing: 5
                Rectangle { width: 2; height: 10; radius: 1; color: Theme.cRed; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    text: "热门搜索"
                    color: Theme.cBright
                    font.pixelSize: 10
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                }
            }
            Flow {
                width: parent.width
                spacing: 5
                Repeater {
                    model: searchPage.hotKeywords
                    Rectangle {
                        width: hotTxt.width + 16; height: 22; radius: 11
                        color: hotMouse.pressed ? Theme.cSurface2 : Theme.cSurface
                        border.width: 1; border.color: Theme.cBorder
                        Text {
                            id: hotTxt
                            anchors.centerIn: parent
                            text: index < 3 ? "# " + modelData : modelData
                            color: index < 3 ? Theme.cRedSoft : Theme.cSub
                            font.pixelSize: 8
                            font.family: Theme.fontFamily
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
                spacing: 5
                Rectangle { width: 2; height: 10; radius: 1; color: Theme.cRed; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    text: "搜索历史"
                    color: Theme.cBright
                    font.pixelSize: 10
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                }
                Item { width: 150; height: 1 }
                Text {
                    text: "清空"
                    color: Theme.cRedSoft
                    font.pixelSize: 8
                    font.family: Theme.fontFamily
                    anchors.verticalCenter: parent.verticalCenter
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -5
                        onClicked: ApiClient.clearSearchHistory(function(d) {
                            if (d && d.code === 200) searchPage.searchHistory = []
                        })
                    }
                }
            }
            Flow {
                visible: searchPage.searchHistory.length > 0
                width: parent.width
                spacing: 5
                Repeater {
                    model: searchPage.searchHistory
                    Rectangle {
                        width: histTxt.width + 16; height: 22; radius: 11
                        color: histMouse.pressed ? Theme.cSurface2 : "transparent"
                        border.width: 1; border.color: Theme.cBorder
                        Text {
                            id: histTxt
                            anchors.centerIn: parent
                            text: modelData
                            color: Theme.cSub
                            font.pixelSize: 8
                            font.family: Theme.fontFamily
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
        anchors.topMargin: 46
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 30
        clip: true
        visible: searchPage.hasSearched && searchPage.activeTab === 0
        model: searchPage.searchResults
        cacheBuffer: 240
        spacing: 0
        boundsBehavior: Flickable.StopAtBounds

        header: Item { width: 1; height: 2 }
        footer: Item { width: 1; height: 8 }

        delegate: Rectangle {
            id: songRow
            x: 6
            width: songList.width - 12
            height: 30
            radius: 8
            color: songRow.isPlaying ? "#241719" : "transparent"
            border.width: songRow.isPlaying ? 1 : 0
            border.color: "#3A2326"

            readonly property bool isPlaying: songRow.songId !== "" && songRow.songId !== undefined
                                            && searchPage.currentSong !== null
                                            && String(searchPage.currentSong.id) === String(songRow.songId)
            readonly property var songId: modelData.id
            readonly property bool liked: searchPage.likedMap[String(modelData.id)] === true
            readonly property int commentTotal: Number(searchPage.countMap[String(modelData.id)] || 0)

            // 序号 / 播放中跳动均衡器
            Text {
                visible: !songRow.isPlaying
                x: 8; y: 9; width: 12
                horizontalAlignment: Text.AlignHCenter
                text: index + 1
                color: Theme.cOff
                font.pixelSize: 8
                font.family: Theme.fontFamily
            }
            Row {
                visible: songRow.isPlaying
                x: 10; y: 11
                spacing: 2
                Rectangle { width: 2; height: 8; radius: 1; color: Theme.cRed }
                Rectangle { y: 2; width: 2; height: 12; radius: 1; color: Theme.cRed }
                Rectangle { y: 4; width: 2; height: 6; radius: 1; color: Theme.cRed }
            }

            Text {
                id: songTitle
                x: 28; y: 3
                width: 200 - 28 - (vipBadge.visible ? 26 : 0)
                text: modelData.name || "未知歌曲"
                color: songRow.isPlaying ? Theme.cRedSoft : Theme.cBright
                font.pixelSize: 10
                font.weight: Font.Medium
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Rectangle {
                id: vipBadge
                visible: modelData.vip === true
                anchors.left: songTitle.right
                anchors.leftMargin: 4
                y: 5
                width: 20; height: 11; radius: 3
                color: Theme.cGoldBg; border.width: 1; border.color: Theme.cGoldLine
                Text {
                    anchors.centerIn: parent
                    text: "VIP"
                    color: Theme.cGold
                    font.pixelSize: 6
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                }
            }
            Text {
                x: 28; y: 16
                width: 176
                text: (modelData.artist || "未知歌手") + (modelData.album ? " · " + modelData.album : "")
                color: Theme.cSub
                font.pixelSize: 8
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            // 红心胶囊
            Rectangle {
                x: 210; y: 7; width: 26; height: 16; radius: 8
                color: songRow.liked ? Theme.cRedTint : Theme.cSurface2
                border.width: 1
                border.color: songRow.liked ? Theme.cRedLine : Theme.cBorder
                AppIcon {
                    anchors.centerIn: parent
                    size: 10; name: "heart"
                    color: songRow.liked ? Theme.cRed : Theme.cOff
                    filled: songRow.liked
                }
            }
            MouseArea {
                x: 205; y: 3; width: 36; height: 24
                onClicked: searchPage.toggleLike(modelData)
            }

            // 评论数胶囊
            Rectangle {
                x: 240; y: 7; width: 46; height: 16; radius: 8
                color: Theme.cSurface2
                border.width: 1; border.color: Theme.cBorder
                Row {
                    anchors.centerIn: parent
                    spacing: 2
                    AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 8; name: "message"; color: Theme.cOff }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: searchPage.fmtCount(songRow.commentTotal)
                        color: Theme.cSub
                        font.pixelSize: 7
                        font.family: Theme.fontFamily
                    }
                }
            }
            MouseArea {
                x: 236; y: 3; width: 54; height: 24
                onClicked: searchPage.openSongComments(modelData)
            }

            AppIcon { x: 294; y: 10; size: 12; name: "more"; color: Theme.cOff }

            // 整行点击播放（放在按钮之下）
            MouseArea {
                x: 0; y: 0; width: 204; height: 30
                onClicked: searchPage.playSong(modelData, searchPage.searchResults)
            }
        }
    }

    // ── 歌单结果 ──
    ListView {
        id: playlistList
        anchors.top: parent.top
        anchors.topMargin: 46
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 30
        clip: true
        visible: searchPage.hasSearched && searchPage.activeTab === 1
        model: searchPage.playlistResults
        cacheBuffer: 200
        boundsBehavior: Flickable.StopAtBounds
        header: Item { width: 1; height: 2 }
        delegate: Rectangle {
            x: 6; width: playlistList.width - 12; height: 34; radius: 8
            color: plMouse.pressed ? Theme.cSurface2 : "transparent"
            CoverArt {
                x: 2; y: 3; width: 28; height: 28; radius: 7
                source: modelData.cover || ""
                fallbackA: "#3B7BB8"; fallbackB: "#1B2A44"
            }
            Text {
                x: 38; y: 4; width: parent.width - 46
                text: modelData.name
                color: Theme.cText
                font.pixelSize: 9; font.weight: Font.Medium
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Text {
                x: 38; y: 19; width: parent.width - 46
                text: searchPage.fmtPlayCount(modelData.playCount)
                      + (modelData.trackCount > 0 ? " · " + modelData.trackCount + " 首" : "")
                      + (modelData.creator ? " · by " + modelData.creator : "")
                color: Theme.cOff
                font.pixelSize: 7
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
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
        anchors.topMargin: 46
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 30
        clip: true
        visible: searchPage.hasSearched && searchPage.activeTab === 2
        model: searchPage.artistResults
        cacheBuffer: 200
        boundsBehavior: Flickable.StopAtBounds
        header: Item { width: 1; height: 2 }
        delegate: Rectangle {
            x: 6; width: artistList.width - 12; height: 34; radius: 8
            color: arMouse.pressed ? Theme.cSurface2 : "transparent"
            CoverArt {
                x: 2; y: 3; width: 28; height: 28; circular: true; radius: 14
                source: modelData.cover || ""
                fallbackA: "#7B62B8"; fallbackB: "#3B2F7A"
            }
            Text {
                x: 38; y: 4; width: parent.width - 46
                text: modelData.name
                color: Theme.cText
                font.pixelSize: 9; font.weight: Font.Medium
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Text {
                x: 38; y: 19; width: parent.width - 46
                text: (modelData.alias ? modelData.alias + " · " : "")
                      + (modelData.albumSize > 0 ? modelData.albumSize + " 张专辑" : "歌手")
                      + " · 点击查看歌曲"
                color: Theme.cOff
                font.pixelSize: 7
                font.family: Theme.fontFamily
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
        anchors.topMargin: 46
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 30
        clip: true
        visible: searchPage.hasSearched && searchPage.activeTab === 3
        model: searchPage.albumResults
        cacheBuffer: 200
        boundsBehavior: Flickable.StopAtBounds
        header: Item { width: 1; height: 2 }
        delegate: Rectangle {
            x: 6; width: albumList.width - 12; height: 34; radius: 8
            color: alMouse.pressed ? Theme.cSurface2 : "transparent"
            CoverArt {
                x: 2; y: 3; width: 28; height: 28; radius: 7
                source: modelData.cover || ""
                fallbackA: "#B85A34"; fallbackB: "#3A2118"
            }
            Text {
                x: 38; y: 4; width: parent.width - 46
                text: modelData.name
                color: Theme.cText
                font.pixelSize: 9; font.weight: Font.Medium
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Text {
                x: 38; y: 19; width: parent.width - 46
                text: modelData.artist + (modelData.size > 0 ? " · " + modelData.size + " 首" : "")
                color: Theme.cOff
                font.pixelSize: 7
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            MouseArea {
                id: alMouse
                anchors.fill: parent
                onClicked: searchPage.openPlaylist("album_" + String(modelData.id))
            }
        }
    }

    // ── 搜索中 / 空结果 / 失败 ──
    Text {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -12
        visible: searchPage.searching
        text: "正在搜索…"
        color: Theme.cOff
        font.pixelSize: 9
        font.family: Theme.fontFamily
    }
    Text {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -12
        visible: !searchPage.searching && searchPage.hasSearched
                 && ((searchPage.activeTab === 0 && searchPage.searchResults.length === 0)
                     || (searchPage.activeTab === 1 && searchPage.playlistResults.length === 0)
                     || (searchPage.activeTab === 2 && searchPage.artistResults.length === 0)
                     || (searchPage.activeTab === 3 && searchPage.albumResults.length === 0))
        text: searchPage.searchError !== "" ? searchPage.searchError : "没有找到相关结果，换个关键词试试"
        color: Theme.cOff
        font.pixelSize: 9
        font.family: Theme.fontFamily
    }

    // ── 底部 Mini 播放栏 ──
    MiniPlayer {
        y: 140
        width: 320
        z: 20
        song: searchPage.currentSong
        playState: searchPage.playState
        progress: searchPage.progress
        queueCount: searchPage.playlistLength
        onOpenPlayer: searchPage.openPlayer()
        onPrevClicked: searchPage.prevClicked()
        onNextClicked: searchPage.nextClicked()
        onPlayPauseClicked: searchPage.playPauseClicked()
        onQueueClicked: searchPage.queueClicked()
    }
}
