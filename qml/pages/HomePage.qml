import QtQuick 2.15
import "../components"
import "../components/Format.js" as Fmt
import "../components/ImageUrl.js" as ImageUrl

// 首页（推荐 / 发现）+ 场景电台分类子页。
// Bili 风格紧凑顶栏（28px）、加大的「为你推荐」卡片，列表按需加载封面。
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
    signal openPlayer()
    signal toastRequested(string msg)

    property var currentSong: null
    property string playState: "idle"

    property int tabIndex: 0               // 0=推荐 1=发现
    property var recommendList: []
    property var cards: []
    property bool loadingRecommend: false
    property bool loadingMoreRecommend: false
    property int recommendOffset: 0
    // 「换一批」数据源：分类热门歌单（playlist/list 支持 offset 翻页，内容真实变化）
    property var refreshCats: ["全部", "华语", "流行", "民谣", "摇滚", "电子", "轻音乐", "说唱", "古风", "影视"]
    property int refreshCatIdx: 0
    property int refreshCatOffset: 0
    property var recommendSeenIds: ({})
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


    readonly property bool hasSong: currentSong !== null && currentSong !== undefined
    readonly property var sceneList: [
        { cat: "学习", t: "学习", s: "专注轻音乐", i: "book-open",   a: "#2E6494", b: "#18293F", ic: "#9ACBF2" },
        { cat: "夜晚", t: "助眠", s: "雨声白噪音", i: "moon",        a: "#44368A", b: "#211C45", ic: "#C2B3F5" },
        { cat: "驾车", t: "通勤", s: "每日热歌",   i: "headphones",  a: "#BE6038", b: "#3E2419", ic: "#FFC094" },
        { cat: "运动", t: "运动", s: "燃脂节拍",   i: "dumbbell",    a: "#B23540", b: "#3D181D", ic: "#FFA3AA" }
    ]
    readonly property var cardColors: [
        ["#31699A", "#1B2E47"], ["#BE6038", "#3E2419"], ["#43825A", "#1D3D28"], ["#414694", "#1E2049"]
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

    function formatCount(count) { return Fmt.count(count) }

    // ── 数据加载 ──
    function loadRecommend(cb) {
        if (homePage.loadingRecommend) return
        homePage.loadingRecommend = true
        ApiClient.recommend(function(d) {
            homePage.loadingRecommend = false
            if (d && d.code === 200) {
                var list = d.recommend || d.playlists || []
                homePage.recommendList = list.slice(0, 12)
                homePage.recommendOffset = 0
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

    // 换一批：从分类热门歌单按 offset 翻页拉取新一批并替换当前卡片（不改动分类子页数据）。
    // 说明：/weapi/personalized/playlist 会忽略 offset、每次都返回同一批歌单，导致「换一批」无变化；
    // 这里改用支持翻页的 /weapi/playlist/list，并轮换分类、过滤已展示过的歌单，保证每次内容都不同。
    function refreshRecommend() {
        if (homePage.loadingRecommend || homePage.loadingMoreRecommend) return
        homePage.loadingMoreRecommend = true
        var cats = homePage.refreshCats
        var cat = cats[homePage.refreshCatIdx % cats.length]
        var offset = homePage.refreshCatOffset
        ApiClient.categoryPlaylists(cat, 12, offset, function(d) {
            homePage.loadingMoreRecommend = false
            if (!(d && d.code === 200)) {
                homePage.toastRequested("换一批失败，请稍后重试")
                return
            }
            var arr = d.playlists || d.result || []
            var picked = []
            var fallback = []
            for (var i = 0; i < arr.length; ++i) {
                var p = arr[i]
                if (!p || p.id === undefined || p.id === null) continue
                var item = {
                    id: p.id,
                    name: p.name || "推荐歌单",
                    picUrl: p.coverImgUrl || p.picUrl || p.cover || "",
                    playcount: p.playCount || p.playcount || 0
                }
                if (fallback.length < 12) fallback.push(item)
                if (picked.length < 12 && !homePage.recommendSeenIds[String(p.id)]) picked.push(item)
            }
            var out = picked.length >= 4 ? picked : fallback
            if (out.length === 0) {
                homePage.toastRequested("没有更多推荐歌单")
                return
            }
            // 记录已展示过的歌单，连续「换一批」不重复
            var seen = {}
            for (var k in homePage.recommendSeenIds) seen[k] = true
            for (var j = 0; j < out.length; ++j) seen[String(out[j].id)] = true
            if (Object.keys(seen).length > 120) {
                seen = {}
                for (j = 0; j < out.length; ++j) seen[String(out[j].id)] = true
            }
            homePage.recommendSeenIds = seen
            homePage.recommendOffset = offset
            homePage.recommendList = out.slice(0, 12)
            homePage.rebuildCards()
            // 下一批：每页 12 条，翻满 3 页换下一个分类
            var nextOffset = offset + 12
            if (nextOffset >= 36) {
                homePage.refreshCatOffset = 0
                homePage.refreshCatIdx = (homePage.refreshCatIdx + 1) % cats.length
            } else {
                homePage.refreshCatOffset = nextOffset
            }
            homePage.toastRequested("已换一批")
        }, function(e) {
            homePage.loadingMoreRecommend = false
            homePage.toastRequested("换一批失败，请稍后重试")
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

    property bool subPage: homePage.categoryCat !== ""

    // 背景
    Image {
        anchors.fill: parent
        source: Theme.bgSource(0)
        sourceSize.width: 320
        sourceSize.height: 170
        smooth: false
    }

    // ══════════════════════════════════════════════
    // 顶栏：退出 + 分段 Tab（推荐 / 发现 / 我的）+ 正在播放 + 搜索
    // ══════════════════════════════════════════════
    Item {
        id: topBar
        width: 320
        height: Theme.titleBarHeight
        visible: !homePage.subPage
        z: 5

        Rectangle {
            id: exitBtn
            x: 6; y: 2; width: 46; height: 24; radius: 12
            color: exitMouse.pressed ? Theme.border : Theme.bgSecondary
            border.width: 1; border.color: Theme.border
            Row {
                anchors.centerIn: parent
                spacing: 3
                AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 11; name: "log-out"; color: Theme.cRedSoft }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "退出"
                    color: Theme.cText
                    font.pixelSize: Theme.fsSub
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }
            MouseArea {
                id: exitMouse
                anchors.fill: parent
                anchors.margins: -3
                onClicked: homePage.exitClicked()
            }
        }

        Rectangle {
            x: 97; y: 2; width: 126; height: 24; radius: 12
            color: "#111218"
            border.width: 1; border.color: Theme.border
            Row {
                x: 2; y: 1
                spacing: 1
                Repeater {
                    model: ["推荐", "发现", "我的"]
                    Rectangle {
                        width: 40; height: 22; radius: 11
                        color: homePage.tabIndex === index ? Theme.cRedTint : "transparent"
                        border.width: homePage.tabIndex === index ? 1 : 0
                        border.color: Theme.cRedLine
                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            color: homePage.tabIndex === index ? Theme.cRedSoft : Theme.cSub
                            font.pixelSize: Theme.fsSub
                            font.weight: homePage.tabIndex === index ? Font.Medium : Font.Normal
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                if (index === 2) homePage.openUser()
                                else homePage.tabIndex = index
                            }
                        }
                    }
                }
            }
        }

        // 正在播放入口（有歌曲时才出现）
        Rectangle {
            visible: homePage.hasSong
            x: 252; y: 2; width: 28; height: 24; radius: 12
            color: npMouse.pressed ? Theme.border : Theme.bgSecondary
            border.width: 1
            border.color: homePage.playState === "playing" ? Theme.cRedLine : Theme.border
            AppIcon {
                anchors.centerIn: parent
                size: 13
                name: "headphones"
                color: homePage.playState === "playing" ? Theme.cRedSoft : Theme.cSub
            }
            MouseArea {
                id: npMouse
                anchors.fill: parent
                anchors.margins: -4
                onClicked: homePage.openPlayer()
            }
        }

        Rectangle {
            id: searchBtn
            x: 286; y: 2; width: 28; height: 24; radius: 12
            color: searchMouse.pressed ? Theme.border : Theme.bgSecondary
            border.width: 1; border.color: Theme.border
            AppIcon {
                anchors.centerIn: parent
                size: 13; name: "search"; color: Theme.cSub
            }
            MouseArea {
                id: searchMouse
                anchors.fill: parent
                anchors.margins: -4
                onClicked: homePage.openSearch()
            }
        }
    }

    // ══════════════════════════════════════════════
    // Tab 0 · 推荐
    // ══════════════════════════════════════════════
    Item {
        id: homeTab
        anchors.fill: parent
        visible: !homePage.subPage && homePage.tabIndex === 0

        // Hero：每日推荐（压缩到 46px）
        Rectangle {
            id: hero
            x: 8; y: 31; width: 304; height: 46; radius: 12
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#331A1E" }
                GradientStop { position: 0.55; color: "#1D1B27" }
                GradientStop { position: 1.0; color: "#191B22" }
            }
            border.width: 1; border.color: "#472A2E"

            MouseArea {
                anchors.fill: parent
                onClicked: homePage.openDaily()
            }

            Text {
                x: 12; y: 4
                text: "DAILY MIX"
                color: "#D08D86"
                font.pixelSize: 7
                font.letterSpacing: 1.3
                font.weight: Font.Medium
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            Text {
                id: dayText
                x: 11; y: 12
                text: homePage.dayNumber
                color: Theme.cBright
                font.pixelSize: 22
                font.weight: Font.DemiBold
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            Text {
                anchors.left: dayText.right
                anchors.leftMargin: 4
                y: 27
                text: homePage.monthWeek
                color: Theme.cSub
                font.pixelSize: Theme.fsMini
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            Rectangle { x: 104; y: 12; width: 1; height: 22; color: "#3F2A2E" }
            Text {
                x: 114; y: 8
                text: "每日推荐"
                color: Theme.cBright
                font.pixelSize: Theme.fsHead
                font.weight: Font.DemiBold
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            Text {
                x: 114; y: 26
                width: 100
                text: "根据你的口味 · 30 首"
                color: Theme.cSub
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            // 私人 FM
            Rectangle {
                x: 230; y: 8; width: 70; height: 30; radius: 15
                color: "#2AE0453C"
            }
            Rectangle {
                id: fmBtn
                x: 232; y: 11; width: 66; height: 24; radius: 12
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#F25F55" }
                    GradientStop { position: 1.0; color: "#D13A32" }
                }
                border.width: 1; border.color: "#66FFA69F"
                Row {
                    anchors.centerIn: parent
                    spacing: 2
                    AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 11; name: "radio"; color: "#FFFFFF" }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "私人FM"
                        color: "#FFFFFF"
                        font.pixelSize: Theme.fsCap
                        font.weight: Font.Medium
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                }
                scale: fmMouse.pressed ? 0.94 : 1.0
                Behavior on scale { NumberAnimation { duration: 80 } }
                MouseArea {
                    id: fmMouse
                    anchors.fill: parent
                    anchors.margins: -2
                    onClicked: homePage.openPersonalFM()
                }
            }
        }

        // 为你推荐
        Rectangle { x: 8; y: 82; width: 3; height: 11; radius: 1.5; color: Theme.cRed }
        Text {
            x: 16; y: 79
            text: "为你推荐"
            color: Theme.cBright
            font.pixelSize: Theme.fsHead
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 8
            y: 80
            spacing: 7

            // 换一批
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: refreshRow.width + 12
                height: 18
                radius: 9
                color: refreshMouse.pressed ? Theme.bgTertiary : "transparent"
                border.width: 1
                border.color: refreshMouse.pressed ? Theme.primary : Theme.border
                Row {
                    id: refreshRow
                    anchors.centerIn: parent
                    spacing: 2
                    AppIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 9
                        name: "refresh-cw"
                        color: homePage.loadingMoreRecommend ? Theme.cOff : Theme.cRedSoft
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: homePage.loadingMoreRecommend ? "换…" : "换一批"
                        color: homePage.loadingMoreRecommend ? Theme.cOff : Theme.cSub
                        font.pixelSize: Theme.fsCap
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                }
                MouseArea {
                    id: refreshMouse
                    anchors.fill: parent
                    anchors.margins: -4
                    enabled: !homePage.loadingMoreRecommend
                    onClicked: homePage.refreshRecommend()
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "更多 ›"
                color: Theme.cSub
                font.pixelSize: Theme.fsSub
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -5
                    onClicked: homePage.openCategoryView("全部", "热门歌单")
                }
            }
        }

        Row {
            x: 8; y: 98
            spacing: 5
            Repeater {
                model: homePage.cards
                Item {
                    width: 72; height: 69
                    CoverArt {
                        x: 9; y: 0; width: 54; height: 54; radius: 12
                        source: modelData.cover || ""
                        fallbackA: modelData.a
                        fallbackB: modelData.b
                    }
                    Text {
                        x: 0; y: 56; width: 72; height: 13
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData.name
                        color: modelData.placeholder ? Theme.cOff : Theme.cText
                        font.pixelSize: Theme.fsBody
                        font.weight: Font.Medium
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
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

        Rectangle { x: 8; y: 34; width: 3; height: 11; radius: 1.5; color: Theme.cRed }
        Text {
            x: 16; y: 31
            text: "场景电台"
            color: Theme.cBright
            font.pixelSize: Theme.fsHead
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 10
            y: 35
            text: "SCENE RADIO"
            color: Theme.cOff
            font.pixelSize: 8
            font.letterSpacing: 1.1
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }

        Row {
            x: 8; y: 49
            spacing: 5
            Repeater {
                model: homePage.sceneList
                Rectangle {
                    width: 72; height: 54; radius: 11
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: modelData.a }
                        GradientStop { position: 1.0; color: modelData.b }
                    }
                    border.width: 1; border.color: "#33FFFFFF"
                    scale: sceneMouse.pressed ? 0.95 : 1.0
                    Behavior on scale { NumberAnimation { duration: 80 } }

                    Rectangle {
                        x: 7; y: 6; width: 22; height: 22; radius: 7
                        color: "#26FFFFFF"
                        AppIcon {
                            anchors.centerIn: parent
                            size: 13
                            name: modelData.i
                            color: modelData.ic
                        }
                    }
                    Text {
                        x: 8; y: 30
                        text: modelData.t
                        color: Theme.cBright
                        font.pixelSize: Theme.fsBody
                        font.weight: Font.DemiBold
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                    Text {
                        x: 8; y: 43
                        text: modelData.s
                        color: "#D9FFFFFF"
                        font.pixelSize: 8
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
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
        Rectangle { x: 8; y: 116; width: 3; height: 11; radius: 1.5; color: Theme.cRed }
        Text {
            x: 16; y: 113
            text: "排行榜"
            color: Theme.cBright
            font.pixelSize: Theme.fsHead
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 10
            y: 116
            text: "全部 ›"
            color: Theme.cSub
            font.pixelSize: Theme.fsSub
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
            MouseArea {
                anchors.fill: parent
                anchors.margins: -5
                onClicked: homePage.openToplist()
            }
        }

        Repeater {
            model: homePage.rankList
            Rectangle {
                x: 8; y: 133 + index * 18; width: 304; height: 17; radius: 6
                color: rankMouse.pressed ? Theme.cSurface2 : "transparent"
                Text {
                    x: 2; y: 0; width: 18; height: 17
                    verticalAlignment: Text.AlignVCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: index + 1
                    color: index === 0 ? Theme.cRedSoft : Theme.cGold
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.Bold
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                Text {
                    x: 24; y: 0; width: 80; height: 17
                    verticalAlignment: Text.AlignVCenter
                    text: modelData.name
                    color: Theme.cText
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                Text {
                    x: 106; y: 0; height: 17
                    width: 180
                    verticalAlignment: Text.AlignVCenter
                    text: modelData.desc
                    color: Theme.cOff
                    font.pixelSize: Theme.fsCap
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                AppIcon {
                    x: 288; y: 4; size: 10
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
            x: 24; y: 137
            visible: homePage.rankList.length === 0
            text: homePage.loadingRank ? "正在加载榜单…" : "榜单加载失败，点击「全部」重试"
            color: Theme.cOff
            font.pixelSize: Theme.fsCap
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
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
            smooth: false
        }

        // 紧凑顶栏（28px）
        Rectangle {
            x: 4; y: 2; width: 30; height: 24; radius: 12
            color: catBackMouse.pressed ? Theme.withAlpha(Theme.primary, 0.20) : Theme.bgSecondary
            border.width: 1; border.color: catBackMouse.pressed ? Theme.primary : Theme.border
            AppIcon { anchors.centerIn: parent; size: 14; name: "chevron-left"; color: Theme.cText }
            MouseArea {
                id: catBackMouse
                anchors.fill: parent
                anchors.margins: -4
                onClicked: homePage.closeCategoryView()
            }
        }
        Text {
            x: 42; y: 7
            text: homePage.categoryTitle + " · 精选歌单"
            color: Theme.cBright
            font.pixelSize: Theme.fsBody
            font.weight: Font.Medium
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 8
            y: 8
            text: homePage.loadingCategory ? "加载中…" : (homePage.categoryList.length + " 个歌单")
            color: Theme.cOff
            font.pixelSize: Theme.fsCap
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
        Rectangle {
            x: 0; y: 29; width: parent.width; height: 1
            color: Theme.withAlpha(Theme.cBorder, 0.6)
        }

        ListSkeleton {
            visible: homePage.loadingCategory && homePage.categoryList.length === 0
            x: 8; y: 35; width: parent.width - 16
            variant: "song"; count: 3
        }

        ListView {
            id: catList
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 32
            anchors.bottom: parent.bottom
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            anchors.bottomMargin: 2
            clip: true
            visible: homePage.categoryList.length > 0
            model: homePage.categoryList
            spacing: 3
            cacheBuffer: 96
            reuseItems: true
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
                width: catList.width; height: 44; radius: 9
                color: catMouse.pressed ? Theme.bgCardHover : Theme.bgSecondary
                border.width: 1
                border.color: Theme.withAlpha(Theme.border, 0.9)

                CoverArt {
                    x: 7; y: 7; width: 30; height: 30; radius: 7
                    source: modelData.cover || ""
                    fallbackA: "#3B7BB8"; fallbackB: "#1B2A44"
                }
                Text {
                    x: 46; y: 5; width: parent.width - 46 - 20
                    text: modelData.name
                    color: Theme.cText
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                Text {
                    x: 46; y: 22; width: parent.width - 46 - 20
                    text: (modelData.count > 0 ? homePage.formatCount(modelData.count) + " 播放" : "")
                          + (modelData.trackCount > 0 ? (modelData.count > 0 ? " · " : "") + modelData.trackCount + " 首" : "")
                          + (modelData.creator ? " · " + modelData.creator : "")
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
                    anchors.rightMargin: 7
                    size: 12; name: "chevron-right"; color: Theme.cOff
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
                    font.pixelSize: Theme.fsBody
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }
        }
    }
}
