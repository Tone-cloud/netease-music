import QtQuick 2.12
import "../components"
import "../components/Format.js" as Fmt

// 首页（推荐 / 发现）+ 场景电台分类子页。已移除底部播放条，内容区铺满 320×170。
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

    property var currentSong: null
    property string playState: "idle"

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

    readonly property bool hasSong: currentSong !== null && currentSong !== undefined
    readonly property var sceneList: [
        { cat: "学习", t: "学习", s: "专注轻音乐", i: "book",       a: "#2E6494", b: "#18293F", ic: "#9ACBF2" },
        { cat: "夜晚", t: "助眠", s: "雨声白噪音", i: "moon",       a: "#44368A", b: "#211C45", ic: "#C2B3F5" },
        { cat: "驾车", t: "通勤", s: "每日热歌",   i: "headphones", a: "#BE6038", b: "#3E2419", ic: "#FFC094" },
        { cat: "运动", t: "运动", s: "燃脂节拍",   i: "dumbbell",   a: "#B23540", b: "#3D181D", ic: "#FFA3AA" }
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
        height: 32
        visible: !homePage.subPage
        z: 5

        Rectangle {
            id: exitBtn
            x: 8; y: 3; width: 50; height: 26; radius: 13
            color: exitMouse.pressed ? Theme.cSurface2 : Theme.cSurface
            border.width: 1; border.color: Theme.cBorder
            Row {
                anchors.centerIn: parent
                spacing: 3
                AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 12; name: "log-out"; color: Theme.cRedSoft }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "退出"
                    color: Theme.cText
                    font.pixelSize: Theme.fsSub
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    renderType: Theme.textRender
                }
            }
            MouseArea {
                id: exitMouse
                anchors.fill: parent
                anchors.margins: -2
                onClicked: homePage.exitClicked()
            }
        }

        Rectangle {
            x: 96; y: 3; width: 128; height: 26; radius: 13
            color: "#0F121B"
            border.width: 1; border.color: Theme.cBorder
            Row {
                x: 2; y: 1
                spacing: 1
                Repeater {
                    model: ["推荐", "发现", "我的"]
                    Rectangle {
                        width: 41; height: 24; radius: 12
                        color: homePage.tabIndex === index ? Theme.cRedTint : "transparent"
                        border.width: homePage.tabIndex === index ? 1 : 0
                        border.color: Theme.cRedLine
                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            color: homePage.tabIndex === index ? Theme.cRedSoft : Theme.cSub
                            font.pixelSize: Theme.fsBody
                            font.weight: homePage.tabIndex === index ? Font.Medium : Font.Normal
                            font.family: Theme.fontFamily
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
            x: 248; y: 3; width: 30; height: 26; radius: 13
            color: npMouse.pressed ? Theme.cSurface2 : Theme.cSurface
            border.width: 1
            border.color: homePage.playState === "playing" ? Theme.cRedLine : Theme.cBorder
            AppIcon {
                anchors.centerIn: parent
                size: 14
                name: "headphones"
                color: homePage.playState === "playing" ? Theme.cRedSoft : Theme.cSub
            }
            MouseArea {
                id: npMouse
                anchors.fill: parent
                anchors.margins: -2
                onClicked: homePage.openPlayer()
            }
        }

        Rectangle {
            id: searchBtn
            x: 282; y: 3; width: 30; height: 26; radius: 13
            color: searchMouse.pressed ? Theme.cSurface2 : Theme.cSurface
            border.width: 1; border.color: Theme.cBorder
            AppIcon {
                anchors.centerIn: parent
                size: 14; name: "search"; color: Theme.cSub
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
    // Tab 0 · 推荐
    // ══════════════════════════════════════════════
    Item {
        id: homeTab
        anchors.fill: parent
        visible: !homePage.subPage && homePage.tabIndex === 0

        // Hero：每日推荐
        Rectangle {
            id: hero
            x: 10; y: 36; width: 300; height: 52; radius: 14
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#331A1E" }
                GradientStop { position: 0.55; color: "#1D1B27" }
                GradientStop { position: 1.0; color: "#151925" }
            }
            border.width: 1; border.color: "#472A2E"

            MouseArea {
                anchors.fill: parent
                onClicked: homePage.openDaily()
            }

            Text {
                x: 13; y: 5
                text: "DAILY MIX"
                color: "#D08D86"
                font.pixelSize: 8
                font.letterSpacing: 1.4
                font.weight: Font.Medium
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
            Text {
                id: dayText
                x: 12; y: 13
                text: homePage.dayNumber
                color: Theme.cBright
                font.pixelSize: 26
                font.weight: Font.DemiBold
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
            Text {
                anchors.left: dayText.right
                anchors.leftMargin: 4
                y: 32
                text: homePage.monthWeek
                color: Theme.cSub
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
            Rectangle { x: 112; y: 13; width: 1; height: 28; color: "#3F2A2E" }
            Text {
                x: 122; y: 11
                text: "每日推荐"
                color: Theme.cBright
                font.pixelSize: Theme.fsHead
                font.weight: Font.DemiBold
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
            Text {
                x: 122; y: 29
                width: 96
                text: "根据你的口味 · 30 首"
                color: Theme.cSub
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            // 私人 FM
            Rectangle {
                x: 219; y: 11; width: 74; height: 32; radius: 16
                color: "#2AE0453C"
            }
            Rectangle {
                id: fmBtn
                x: 222; y: 14; width: 68; height: 26; radius: 13
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#F25F55" }
                    GradientStop { position: 1.0; color: "#D13A32" }
                }
                border.width: 1; border.color: "#66FFA69F"
                Row {
                    anchors.centerIn: parent
                    spacing: 3
                    AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 12; name: "radio"; color: "#FFFFFF" }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "私人FM"
                        color: "#FFFFFF"
                        font.pixelSize: Theme.fsSub
                        font.weight: Font.Medium
                        font.family: Theme.fontFamily
                        renderType: Theme.textRender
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
        Rectangle { x: 12; y: 97; width: 3; height: 12; radius: 1.5; color: Theme.cRed }
        Text {
            x: 20; y: 94
            text: "为你推荐"
            color: Theme.cBright
            font.pixelSize: Theme.fsHead
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
            renderType: Theme.textRender
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 12
            y: 97
            text: "更多 ›"
            color: Theme.cSub
            font.pixelSize: Theme.fsSub
            font.family: Theme.fontFamily
            renderType: Theme.textRender
            MouseArea {
                anchors.fill: parent
                anchors.margins: -6
                onClicked: homePage.openCategoryView("全部", "热门歌单")
            }
        }

        Row {
            x: 10; y: 113
            spacing: 6
            Repeater {
                model: homePage.cards
                Item {
                    width: 71; height: 55
                    CoverArt {
                        x: 13; y: 0; width: 44; height: 44; radius: 10
                        source: modelData.cover || ""
                        fallbackA: modelData.a
                        fallbackB: modelData.b
                    }
                    Text {
                        x: 0; y: 45; width: 71; height: 12
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData.name
                        color: modelData.placeholder ? Theme.cOff : Theme.cText
                        font.pixelSize: Theme.fsSub
                        font.family: Theme.fontFamily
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

        Rectangle { x: 12; y: 37; width: 3; height: 12; radius: 1.5; color: Theme.cRed }
        Text {
            x: 20; y: 34
            text: "场景电台"
            color: Theme.cBright
            font.pixelSize: Theme.fsHead
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
            renderType: Theme.textRender
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 12
            y: 38
            text: "SCENE RADIO"
            color: Theme.cOff
            font.pixelSize: 8
            font.letterSpacing: 1.2
            font.family: Theme.fontFamily
            renderType: Theme.textRender
        }

        Row {
            x: 10; y: 53
            spacing: 6
            Repeater {
                model: homePage.sceneList
                Rectangle {
                    width: 71; height: 54; radius: 12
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
                        renderType: Theme.textRender
                    }
                    Text {
                        x: 8; y: 43
                        text: modelData.s
                        color: "#D9FFFFFF"
                        font.pixelSize: 8
                        font.family: Theme.fontFamily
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
        Rectangle { x: 12; y: 116; width: 3; height: 12; radius: 1.5; color: Theme.cRed }
        Text {
            x: 20; y: 113
            text: "排行榜"
            color: Theme.cBright
            font.pixelSize: Theme.fsHead
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
            renderType: Theme.textRender
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 12
            y: 116
            text: "全部 ›"
            color: Theme.cSub
            font.pixelSize: Theme.fsSub
            font.family: Theme.fontFamily
            renderType: Theme.textRender
            MouseArea {
                anchors.fill: parent
                anchors.margins: -6
                onClicked: homePage.openToplist()
            }
        }

        Repeater {
            model: homePage.rankList
            Rectangle {
                x: 10; y: 131 + index * 18; width: 300; height: 17; radius: 6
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
                    renderType: Theme.textRender
                }
                Text {
                    x: 24; y: 0; width: 78; height: 17
                    verticalAlignment: Text.AlignVCenter
                    text: modelData.name
                    color: Theme.cText
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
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
            x: 24; y: 134
            visible: homePage.rankList.length === 0
            text: homePage.loadingRank ? "正在加载榜单…" : "榜单加载失败，点击「全部」重试"
            color: Theme.cOff
            font.pixelSize: Theme.fsCap
            font.family: Theme.fontFamily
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

        Rectangle {
            x: 8; y: 3; width: 28; height: 26; radius: 13
            color: catBackMouse.pressed ? Theme.cSurface2 : Theme.cSurface
            border.width: 1; border.color: Theme.cBorder
            AppIcon { anchors.centerIn: parent; size: 14; name: "chevron-left"; color: Theme.cText }
            MouseArea {
                id: catBackMouse
                anchors.fill: parent
                anchors.margins: -2
                onClicked: homePage.closeCategoryView()
            }
        }
        Text {
            x: 44; y: 8
            text: homePage.categoryTitle + " · 精选歌单"
            color: Theme.cBright
            font.pixelSize: Theme.fsHead
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
            renderType: Theme.textRender
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 12
            y: 11
            text: homePage.loadingCategory ? "加载中…" : (homePage.categoryList.length + " 个歌单")
            color: Theme.cOff
            font.pixelSize: Theme.fsCap
            font.family: Theme.fontFamily
            renderType: Theme.textRender
        }

        ListView {
            id: catList
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 36
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 2
            clip: true
            model: homePage.categoryList
            spacing: 3
            cacheBuffer: 180
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
                x: 8; width: catList.width - 16; height: 46; radius: 10
                color: catMouse.pressed ? Theme.cSurface2 : "#141824"

                CoverArt {
                    x: 6; y: 6; width: 34; height: 34; radius: 8
                    source: modelData.cover || ""
                    fallbackA: "#3B7BB8"; fallbackB: "#1B2A44"
                }
                Text {
                    x: 48; y: 7; width: parent.width - 48 - 22
                    text: modelData.name
                    color: Theme.cBright
                    font.pixelSize: Theme.fsBody
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                Text {
                    x: 48; y: 23; width: parent.width - 48 - 22
                    text: (modelData.count > 0 ? homePage.formatCount(modelData.count) + " 播放" : "")
                          + (modelData.trackCount > 0 ? (modelData.count > 0 ? " · " : "") + modelData.trackCount + " 首" : "")
                          + (modelData.creator ? " · " + modelData.creator : "")
                    color: Theme.cOff
                    font.pixelSize: Theme.fsCap
                    font.family: Theme.fontFamily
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
                    id: catMouse
                    anchors.fill: parent
                    onClicked: homePage.openPlaylist(String(modelData.id))
                }
            }

            footer: Item {
                width: 1
                height: (homePage.categoryList.length === 0 && !homePage.loadingCategory) ? 110 : 6
                Text {
                    anchors.centerIn: parent
                    visible: homePage.categoryList.length === 0 && !homePage.loadingCategory
                    text: "暂无歌单，返回试试其它场景"
                    color: Theme.cOff
                    font.pixelSize: Theme.fsBody
                    font.family: Theme.fontFamily
                    renderType: Theme.textRender
                }
            }
        }
    }
}
