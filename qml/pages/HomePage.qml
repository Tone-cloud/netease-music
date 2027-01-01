import QtQuick 2.12
import "../components"

// 首页（推荐 / 发现双 Tab）+ 场景电台分类列表 + 底部 Mini 播放栏
Rectangle {
    id: homePage
    objectName: "home"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.cBg
    clip: true

    signal exitClicked()
    signal openSearch()
    signal openUser()
    signal openPlaylist(string id)
    signal openToplist()
    signal openDaily()
    signal openPersonalFM()
    signal playSong(var song)
    signal openPlayer()
    signal prevClicked()
    signal nextClicked()
    signal playPauseClicked()
    signal queueClicked()

    property bool isLoggedIn: false
    property string userName: ""
    property var currentSong: null
    property string playState: "idle"
    property real playPosition: 0
    property real playDuration: 0
    property int playlistLength: 0

    property int tabIndex: 0               // 0=推荐 1=发现
    property var recommendList: []
    property var cards: []
    property bool loadingRecommend: false
    property string lastRecommendDay: ""
    property var rankList: []
    property bool loadingRank: false
    property string lastRankDay: ""
    property string categoryCat: ""        // 非空时显示分类歌单子页
    property string categoryTitle: ""
    property var categoryList: []
    property bool loadingCategory: false

    property string dayNumber: "1"
    property string monthWeek: "1月 · 周一"

    readonly property var sceneList: [
        { cat: "学习", t: "学习", s: "专注轻音乐", i: "book",       a: "#2C5E8A", b: "#1A2E44", ic: "#8FC4EC" },
        { cat: "夜晚", t: "助眠", s: "雨声白噪音", i: "moon",       a: "#3B2F7A", b: "#1E1A3C", ic: "#B9A8F0" },
        { cat: "驾车", t: "通勤", s: "每日热歌",   i: "headphones", a: "#B85A34", b: "#3A2118", ic: "#F5B58A" },
        { cat: "运动", t: "运动", s: "燃脂节拍",   i: "dumbbell",   a: "#A8323E", b: "#38161B", ic: "#FF9AA2" }
    ]
    readonly property var cardColors: [
        ["#2C5E8A", "#1A2E44"], ["#B85A34", "#3A2118"], ["#3F7A52", "#1B3A26"], ["#3B3F8A", "#1C1E44"]
    ]

    Component.onCompleted: {
        var d = new Date()
        homePage.dayNumber = String(d.getDate())
        homePage.monthWeek = (d.getMonth() + 1) + "月 · " + ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][d.getDay()]
        homePage.loadRecommend()
        homePage.loadRank()
    }

    function todayStr() {
        var d = new Date()
        return d.getFullYear() + "-" + (d.getMonth() + 1) + "-" + d.getDate()
    }

    function formatCount(count) {
        var n = Number(count || 0)
        if (n <= 0) return ""
        if (n >= 100000000) return (n / 100000000).toFixed(1) + "亿"
        if (n >= 10000) return (n / 10000).toFixed(n >= 100000 ? 0 : 1) + "万"
        return String(n)
    }

    // ── 数据加载 ──
    function loadRecommend(cb) {
        if (homePage.loadingRecommend) return
        homePage.loadingRecommend = true
        ApiClient.recommend(function(d) {
            homePage.loadingRecommend = false
            if (d && d.code === 200) {
                var list = d.recommend || d.playlists || []
                homePage.recommendList = list.slice(0, 12)
                homePage.rebuildCards()
                homePage.lastRecommendDay = homePage.todayStr()
                if (cb) cb(true)
            } else {
                if (homePage.cards.length === 0) homePage.rebuildCards()
                if (cb) cb(false)
            }
        }, function(e) {
            homePage.loadingRecommend = false
            if (homePage.cards.length === 0) homePage.rebuildCards()
            if (cb) cb(false)
        })
    }

    function rebuildCards() {
        var src = homePage.recommendList.slice(0, 4)
        var out = []
        for (var i = 0; i < 4; ++i) {
            var p = src[i]
            var colors = homePage.cardColors[i % homePage.cardColors.length]
            if (p) {
                out.push({
                    id: p.id, name: p.name || "推荐歌单", cover: p.picUrl || p.coverImgUrl || "",
                    count: p.playcount || 0, placeholder: false, a: colors[0], b: colors[1]
                })
            } else {
                out.push({
                    id: "", name: homePage.loadingRecommend ? "加载中…" : "暂无推荐", cover: "",
                    count: 0, placeholder: true, a: colors[0], b: colors[1]
                })
            }
        }
        homePage.cards = out
    }

    function loadRank() {
        if (homePage.loadingRank) return
        homePage.loadingRank = true
        ApiClient.toplist(function(d) {
            homePage.loadingRank = false
            var out = []
            if (d && d.code === 200 && d.list) {
                for (var i = 0; i < Math.min(2, d.list.length); ++i) {
                    var item = d.list[i]
                    out.push({
                        id: item.id, name: item.name || "榜单",
                        desc: (item.updateFrequency || "每日更新") + " · " + (item.name || "")
                    })
                }
                homePage.rankList = out
                homePage.lastRankDay = homePage.todayStr()
            }
        }, function(e) {
            homePage.loadingRank = false
        })
    }

    function openCategoryView(cat, title) {
        homePage.categoryCat = cat
        homePage.categoryTitle = title
        homePage.categoryList = []
        homePage.loadingCategory = true
        ApiClient.categoryPlaylists(cat, 30, 0, function(d) {
            homePage.loadingCategory = false
            if (homePage.categoryCat !== cat) return
            var out = []
            if (d && d.code === 200) {
                var arr = d.playlists || d.result || []
                for (var i = 0; i < arr.length; ++i) {
                    var p = arr[i]
                    out.push({
                        id: p.id, name: p.name || "歌单",
                        cover: p.coverImgUrl || p.picUrl || "",
                        count: p.playCount || p.playcount || 0,
                        creator: p.creator ? (p.creator.nickname || "") : "",
                        trackCount: p.trackCount || 0
                    })
                }
            }
            homePage.categoryList = out
        }, function(e) {
            homePage.loadingCategory = false
        })
    }

    function closeCategoryView() {
        homePage.categoryCat = ""
        homePage.categoryTitle = ""
        homePage.categoryList = []
    }

    onTabIndexChanged: {
        if (homePage.tabIndex === 1 && homePage.rankList.length === 0 && !homePage.loadingRank)
            homePage.loadRank()
    }

    // 背景
    Image {
        anchors.fill: parent
        source: Theme.bgSource(0)
        sourceSize.width: 320
        sourceSize.height: 170
        smooth: true
    }

    property bool subPage: homePage.categoryCat !== ""

    // ══════════════════════════════════════════════
    // 顶栏：退出胶囊 + Tab（推荐 / 发现 / 我的）+ 搜索胶囊
    // ══════════════════════════════════════════════
    Item {
        id: topBar
        width: 320
        height: 24
        visible: !homePage.subPage
        z: 5

        Rectangle {
            id: exitBtn
            x: 5; y: 2; width: 46; height: 20; radius: 10
            color: exitMouse.pressed ? Theme.cSurface2 : Theme.cSurface
            border.width: 1; border.color: Theme.cBorder
            Row {
                anchors.centerIn: parent
                spacing: 3
                AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 9; name: "log-out"; color: Theme.cRedSoft }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "退出"
                    color: Theme.cBright
                    font.pixelSize: 9
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                }
            }
            MouseArea {
                id: exitMouse
                anchors.fill: parent
                anchors.margins: -2
                onClicked: homePage.exitClicked()
            }
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 2
            spacing: 2
            Repeater {
                model: ["推荐", "发现", "我的"]
                Rectangle {
                    width: homePage.tabIndex === index ? 40 : 34
                    height: 20
                    radius: 10
                    color: homePage.tabIndex === index ? Theme.cRedTint : "transparent"
                    border.width: homePage.tabIndex === index ? 1 : 0
                    border.color: Theme.cRedLine
                    Text {
                        anchors.centerIn: parent
                        text: modelData
                        color: homePage.tabIndex === index ? Theme.cRedSoft : Theme.cSub
                        font.pixelSize: 9
                        font.weight: homePage.tabIndex === index ? Font.Medium : Font.Normal
                        font.family: Theme.fontFamily
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -3
                        onClicked: {
                            if (index === 2) homePage.openUser()
                            else homePage.tabIndex = index
                        }
                    }
                }
            }
        }

        Rectangle {
            x: 288; y: 2; width: 27; height: 20; radius: 10
            color: searchMouse.pressed ? Theme.cSurface2 : Theme.cSurface
            border.width: 1; border.color: Theme.cBorder
            AppIcon {
                anchors.centerIn: parent
                size: 11; name: "search"; color: Theme.cSub
            }
            MouseArea {
                id: searchMouse
                anchors.fill: parent
                anchors.margins: -2
                onClicked: homePage.openSearch()
            }
        }
    }

    // ══════════════════════════════════════════════
    // Tab 0 · 推荐首页
    // ══════════════════════════════════════════════
    Item {
        id: homeTab
        anchors.fill: parent
        visible: !homePage.subPage && homePage.tabIndex === 0

        // Hero：每日推荐
        Rectangle {
            id: hero
            x: 8; y: 28; width: 304; height: 46; radius: 12
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#2E181B" }
                GradientStop { position: 0.55; color: "#1D1922" }
                GradientStop { position: 1.0; color: "#151823" }
            }
            border.width: 1; border.color: "#3E2528"

            MouseArea {
                anchors.fill: parent
                onClicked: homePage.openDaily()
            }

            Text {
                x: 12; y: 5
                text: "DAILY MIX"
                color: "#B4736F"
                font.pixelSize: 6
                font.letterSpacing: 1.5
                font.weight: Font.Medium
                font.family: Theme.fontFamily
            }
            Text {
                id: dayText
                x: 12; y: 12
                text: homePage.dayNumber
                color: Theme.cBright
                font.pixelSize: 24
                font.weight: Font.DemiBold
                font.family: Theme.fontFamily
            }
            Text {
                anchors.left: dayText.right
                anchors.leftMargin: 3
                y: 24
                text: homePage.monthWeek
                color: Theme.cSub
                font.pixelSize: 8
                font.family: Theme.fontFamily
            }
            Rectangle { x: 92; y: 12; width: 1; height: 22; color: "#3A2528" }
            Text {
                x: 102; y: 11
                text: "每日推荐"
                color: Theme.cBright
                font.pixelSize: 12
                font.weight: Font.Medium
                font.family: Theme.fontFamily
            }
            Text {
                x: 102; y: 28
                text: "根据你的口味 · 30 首"
                color: Theme.cSub
                font.pixelSize: 8
                font.family: Theme.fontFamily
            }

            // 装饰小唱片（取第一张推荐封面）
            Rectangle {
                x: 198; y: 8; width: 30; height: 30; radius: 15
                color: "#12FFFFFF"
                border.width: 1; border.color: "#20FFFFFF"
            }
            CoverArt {
                x: 203; y: 13; width: 20; height: 20
                circular: true; radius: 10
                source: homePage.cards.length > 0 && !homePage.cards[0].placeholder ? homePage.cards[0].cover : ""
                fallbackA: "#3B82C4"; fallbackB: "#1B3A5C"
            }

            // 私人 FM
            Rectangle {
                x: 237; y: 8; width: 70; height: 30; radius: 15
                color: "#2AE0453C"
            }
            Rectangle {
                id: fmBtn
                x: 240; y: 11; width: 64; height: 24; radius: 12
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#F05A50" }
                    GradientStop { position: 1.0; color: "#C7362E" }
                }
                Row {
                    anchors.centerIn: parent
                    spacing: 3
                    AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 10; name: "radio"; color: "#FFFFFF" }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "私人FM"
                        color: "#FFFFFF"
                        font.pixelSize: 9
                        font.weight: Font.Medium
                        font.family: Theme.fontFamily
                    }
                }
                scale: fmMouse.pressed ? 0.94 : 1.0
                Behavior on scale { NumberAnimation { duration: 80 } }
                MouseArea {
                    id: fmMouse
                    anchors.fill: parent
                    onClicked: homePage.openPersonalFM()
                }
            }
        }

        // 为你推荐
        Rectangle { x: 8; y: 78; width: 2; height: 10; radius: 1; color: Theme.cRed }
        Text {
            x: 14; y: 76
            text: "为你推荐"
            color: Theme.cBright
            font.pixelSize: 10
            font.weight: Font.Medium
            font.family: Theme.fontFamily
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 8
            y: 78
            text: "更多 ›"
            color: Theme.cOff
            font.pixelSize: 8
            font.family: Theme.fontFamily
            MouseArea {
                anchors.fill: parent
                anchors.margins: -4
                onClicked: homePage.openCategoryView("全部", "热门歌单")
            }
        }

        Row {
            x: 8; y: 90
            spacing: 6
            Repeater {
                model: homePage.cards
                Item {
                    width: 70; height: 48
                    CoverArt {
                        width: 36; height: 36; radius: 8
                        source: modelData.cover || ""
                        fallbackA: modelData.a
                        fallbackB: modelData.b
                    }
                    Text {
                        y: 37; width: 68
                        text: modelData.name
                        color: modelData.placeholder ? Theme.cOff : Theme.cText
                        font.pixelSize: 9
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !modelData.placeholder && modelData.id !== ""
                        onClicked: homePage.openPlaylist(String(modelData.id))
                    }
                }
            }
        }
    }

    // ══════════════════════════════════════════════
    // Tab 1 · 发现（场景电台 + 排行榜）
    // ══════════════════════════════════════════════
    Item {
        id: discoverTab
        anchors.fill: parent
        visible: !homePage.subPage && homePage.tabIndex === 1

        // 场景电台
        Rectangle { x: 8; y: 30; width: 2; height: 10; radius: 1; color: Theme.cRed }
        Text {
            x: 14; y: 28
            text: "场景电台"
            color: Theme.cBright
            font.pixelSize: 10
            font.weight: Font.Medium
            font.family: Theme.fontFamily
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 8
            y: 31
            text: "SCENE RADIO"
            color: Theme.cOff
            font.pixelSize: 5
            font.letterSpacing: 1.2
            font.family: Theme.fontFamily
        }

        Row {
            x: 8; y: 44
            spacing: 6
            Repeater {
                model: homePage.sceneList
                Rectangle {
                    width: 70; height: 46; radius: 10
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: modelData.a }
                        GradientStop { position: 1.0; color: modelData.b }
                    }
                    border.width: 1; border.color: "#26FFFFFF"
                    scale: sceneMouse.pressed ? 0.95 : 1.0
                    Behavior on scale { NumberAnimation { duration: 80 } }

                    AppIcon {
                        x: 8; y: 7; size: 14
                        name: modelData.i
                        color: modelData.ic
                    }
                    Text {
                        x: 8; y: 24
                        text: modelData.t
                        color: Theme.cBright
                        font.pixelSize: 9
                        font.weight: Font.Medium
                        font.family: Theme.fontFamily
                    }
                    Text {
                        x: 8; y: 35
                        text: modelData.s
                        color: "#CCFFFFFF"
                        font.pixelSize: 6
                        font.family: Theme.fontFamily
                    }
                    MouseArea {
                        id: sceneMouse
                        anchors.fill: parent
                        onClicked: homePage.openCategoryView(modelData.cat, modelData.t)
                    }
                }
            }
        }

        // 排行榜
        Rectangle { x: 8; y: 96; width: 2; height: 10; radius: 1; color: Theme.cRed }
        Text {
            x: 14; y: 94
            text: "排行榜"
            color: Theme.cBright
            font.pixelSize: 10
            font.weight: Font.Medium
            font.family: Theme.fontFamily
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 8
            y: 96
            text: "全部 ›"
            color: Theme.cOff
            font.pixelSize: 8
            font.family: Theme.fontFamily
            MouseArea {
                anchors.fill: parent
                anchors.margins: -4
                onClicked: homePage.openToplist()
            }
        }

        Repeater {
            model: homePage.rankList
            Rectangle {
                x: 8; y: 108 + index * 16; width: 304; height: 14; radius: 4
                color: rankMouse.pressed ? Theme.cSurface2 : "transparent"
                Text {
                    x: 0; y: 0; width: 12; height: 14
                    verticalAlignment: Text.AlignVCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: index + 1
                    color: index === 0 ? Theme.cRed : Theme.cGold
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.family: Theme.fontFamily
                }
                Text {
                    x: 16; y: 1
                    text: modelData.name
                    color: Theme.cText
                    font.pixelSize: 9
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                }
                Text {
                    x: 52; y: 2
                    text: modelData.desc
                    color: Theme.cOff
                    font.pixelSize: 7
                    font.family: Theme.fontFamily
                }
                AppIcon {
                    x: 290; y: 3; size: 9
                    name: "chevron-right"; color: Theme.cOff
                }
                MouseArea {
                    id: rankMouse
                    anchors.fill: parent
                    onClicked: homePage.openPlaylist("top_" + String(modelData.id))
                }
            }
        }
        Text {
            x: 16; y: 112
            visible: homePage.rankList.length === 0
            text: homePage.loadingRank ? "正在加载榜单…" : "榜单加载失败，点击「全部」重试"
            color: Theme.cOff
            font.pixelSize: 8
            font.family: Theme.fontFamily
        }
    }

    // ══════════════════════════════════════════════
    // 场景电台 · 歌单列表子页
    // ══════════════════════════════════════════════
    Rectangle {
        id: categoryView
        anchors.fill: parent
        color: Theme.cBg
        visible: homePage.subPage
        z: 10

        Image {
            anchors.fill: parent
            source: Theme.bgSource(0)
            sourceSize.width: 320; sourceSize.height: 170
            smooth: true
        }

        Rectangle {
            x: 5; y: 2; width: 24; height: 20; radius: 10
            color: catBackMouse.pressed ? Theme.cSurface2 : Theme.cSurface
            border.width: 1; border.color: Theme.cBorder
            AppIcon { anchors.centerIn: parent; size: 12; name: "chevron-left"; color: Theme.cText }
            MouseArea {
                id: catBackMouse
                anchors.fill: parent
                anchors.margins: -2
                onClicked: homePage.closeCategoryView()
            }
        }
        Text {
            x: 35; y: 6
            text: homePage.categoryTitle + " · 精选歌单"
            color: Theme.cBright
            font.pixelSize: 10
            font.weight: Font.Medium
            font.family: Theme.fontFamily
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 8
            y: 7
            text: homePage.loadingCategory ? "加载中…" : (homePage.categoryList.length + " 个歌单")
            color: Theme.cOff
            font.pixelSize: 8
            font.family: Theme.fontFamily
        }

        ListView {
            id: catList
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 26
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 30
            clip: true
            model: homePage.categoryList
            spacing: 3
            cacheBuffer: 160
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
                x: 6; width: catList.width - 12; height: 34; radius: 8
                color: catMouse.pressed ? Theme.cSurface2 : "transparent"

                CoverArt {
                    x: 2; y: 3; width: 28; height: 28; radius: 7
                    source: modelData.cover || ""
                    fallbackA: "#3B7BB8"; fallbackB: "#1B2A44"
                }
                Text {
                    x: 38; y: 4; width: parent.width - 46
                    text: modelData.name
                    color: Theme.cText
                    font.pixelSize: 9
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                Text {
                    x: 38; y: 19; width: parent.width - 46
                    text: (modelData.count > 0 ? homePage.formatCount(modelData.count) + " 播放" : "")
                          + (modelData.trackCount > 0 ? " · " + modelData.trackCount + " 首" : "")
                          + (modelData.creator ? " · by " + modelData.creator : "")
                    color: Theme.cOff
                    font.pixelSize: 7
                    font.family: Theme.fontFamily
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                MouseArea {
                    id: catMouse
                    anchors.fill: parent
                    onClicked: homePage.openPlaylist(String(modelData.id))
                }
            }

            footer: Item {
                width: 1
                height: (homePage.categoryList.length === 0 && !homePage.loadingCategory) ? 110 : 4
                Text {
                    anchors.centerIn: parent
                    visible: homePage.categoryList.length === 0 && !homePage.loadingCategory
                    text: "暂无歌单，返回试试其它场景"
                    color: Theme.cOff
                    font.pixelSize: 8
                    font.family: Theme.fontFamily
                }
            }
        }
    }

    // ══════════════════════════════════════════════
    // 底部 Mini 播放栏
    // ══════════════════════════════════════════════
    MiniPlayer {
        y: 140
        width: 320
        song: homePage.currentSong
        playState: homePage.playState
        progress: homePage.playDuration > 0 ? Math.max(0, Math.min(1, homePage.playPosition / homePage.playDuration)) : 0
        queueCount: homePage.playlistLength
        z: 25
        onOpenPlayer: homePage.openPlayer()
        onPrevClicked: homePage.prevClicked()
        onNextClicked: homePage.nextClicked()
        onPlayPauseClicked: homePage.playPauseClicked()
        onQueueClicked: homePage.queueClicked()
    }
}
