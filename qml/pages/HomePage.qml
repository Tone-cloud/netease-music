import QtQuick 2.12
import "../components"

Rectangle {
    id: homePage
    objectName: "home"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.bgPrimary

    signal backButtonClicked()
    signal openPlaylist(string id)
    signal openSearch()
    signal openSearchWithKeyword(string kw)
    signal openLogin()
    signal openUser()
    signal openToplist(int idx)
    signal openLocal()
    signal openDownload()
    signal openPersonalFM()
    signal playSong(var song)
    signal showToast(string msg)

    property bool isLoggedIn: false
    property string userName: ""
    property var recommendList: []
    property bool loadingRecommend: false
    property int tabIndex: 0
    property string lastRecommendDay: ""

    // 顶部柔和品牌光晕
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 110
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#33C62F2F" }
            GradientStop { position: 0.55; color: "#12C62F2F" }
            GradientStop { position: 1.0; color: "#000C0D12" }
        }
    }

    function todayStr() {
        var d = new Date()
        return d.getFullYear() + "-" + (d.getMonth() + 1) + "-" + d.getDate()
    }

    onVisibleChanged: {
        if (visible) {
            tabIndex = 0
            if (homePage.recommendList.length === 0 || todayStr() !== homePage.lastRecommendDay) {
                homePage.loadRecommend()
            }
        }
    }

    function formatPlayCount(count) {
        if (!count || count <= 0) return ""
        if (count >= 100000000) return (count / 100000000).toFixed(1) + "亿"
        if (count >= 10000) return (count / 10000).toFixed(count >= 100000 ? 0 : 1) + "万"
        return String(count)
    }

    // ── 主内容（可纵向滚动）──
    Flickable {
        id: contentFlick
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: tabBar.top
        contentWidth: width
        contentHeight: contentColumn.height
        clip: true
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: contentColumn
            width: parent.width
            padding: 0
            spacing: 0

            // ── 顶部品牌栏 ──
            Item {
                width: parent.width
                height: 42

                // 品牌 Logo
                Rectangle {
                    id: logoMark
                    x: 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    height: 30
                    radius: 15
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Theme.primaryLight }
                        GradientStop { position: 1.0; color: Theme.primaryDark }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: "♪"
                        color: "white"
                        font.pixelSize: Theme.fontBody
                        font.bold: true
                        font.family: Theme.fontFamily
                    }
                }

                Column {
                    anchors.left: logoMark.right
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0
                    Text {
                        text: "网易云音乐"
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontBody
                        font.bold: true
                        font.family: Theme.fontFamily
                    }
                    Text {
                        text: "发现 · 听见好音乐"
                        color: Theme.textTertiary
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                    }
                }

                // 用户胶囊
                Rectangle {
                    id: userPill
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(118, pillContent.width + 16)
                    height: 26
                    radius: 13
                    color: userMouse.pressed ? Theme.bgCardHover : Theme.withAlpha(Theme.bgCard, 0.9)
                    border.color: Theme.borderLight
                    border.width: 1

                    Row {
                        id: pillContent
                        anchors.centerIn: parent
                        spacing: 5
                        Rectangle {
                            width: 18
                            height: 18
                            radius: 9
                            color: homePage.isLoggedIn ? Theme.primary : Theme.bgTertiary
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                anchors.centerIn: parent
                                text: homePage.isLoggedIn && homePage.userName.length > 0
                                      ? homePage.userName.charAt(0) : "人"
                                color: homePage.isLoggedIn ? "white" : Theme.textSecondary
                                font.pixelSize: Theme.fontTiny
                                font.bold: true
                                font.family: Theme.fontFamily
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: homePage.isLoggedIn
                                  ? (homePage.userName.length > 0 ? homePage.userName : "已登录")
                                  : "未登录"
                            color: homePage.isLoggedIn ? Theme.textPrimary : Theme.textSecondary
                            font.pixelSize: Theme.fontTiny
                            font.family: Theme.fontFamily
                            elide: Text.ElideRight
                            width: Math.min(78, implicitWidth)
                        }
                    }
                    MouseArea {
                        id: userMouse
                        anchors.fill: parent
                        anchors.margins: -2
                        onClicked: homePage.openUser()
                    }
                }
            }

            // ── 快捷入口 ──
            Row {
                x: 10
                width: parent.width - 20
                spacing: 8

                QuickActionCard {
                    width: (parent.width - parent.spacing) / 2
                    height: 44
                    icon: "日"
                    label: "每日推荐"
                    subtitle: "为你精选"
                    gradFrom: Theme.gradientWarmFrom
                    gradTo: Theme.gradientWarmTo
                    onClicked: homePage.openPlaylist("daily")
                }
                QuickActionCard {
                    width: (parent.width - parent.spacing) / 2
                    height: 44
                    icon: "FM"
                    label: "私人 FM"
                    subtitle: "无限好歌"
                    gradFrom: "#C24A5B"
                    gradTo: "#7C1F35"
                    onClicked: homePage.openPersonalFM()
                }
            }

            // ── 推荐歌单标题栏 ──
            Item {
                x: 10
                width: parent.width - 20
                height: 26

                Rectangle {
                    width: 3
                    height: 12
                    radius: 2
                    color: Theme.primary
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: "推荐歌单"
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                    font.family: Theme.fontFamily
                }
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 68
                    anchors.verticalCenter: parent.verticalCenter
                    text: homePage.loadingRecommend ? "加载中..." : "根据你的口味推荐"
                    color: Theme.textTertiary
                    font.pixelSize: Theme.fontTiny
                    font.family: Theme.fontFamily
                }

                Rectangle {
                    id: refreshBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24
                    height: 24
                    radius: 12
                    color: refreshMouse.pressed ? Theme.withAlpha(Theme.primary, 0.35) : Theme.bgCard
                    border.color: Theme.borderLight
                    border.width: 1

                    Text {
                        id: refreshIcon
                        anchors.centerIn: parent
                        text: "↻"
                        color: homePage.loadingRecommend ? Theme.primaryLight : Theme.textSecondary
                        font.pixelSize: Theme.fontBody
                        font.bold: true
                        font.family: Theme.fontFamily
                        transformOrigin: Item.Center
                        NumberAnimation on rotation {
                            running: homePage.loadingRecommend
                            loops: Animation.Infinite
                            from: 0
                            to: 360
                            duration: 900
                        }
                    }
                    MouseArea {
                        id: refreshMouse
                        anchors.fill: parent
                        anchors.margins: -4
                        onClicked: homePage.loadRecommend(function(ok) {
                            homePage.showToast(ok ? "推荐内容已刷新" : "刷新失败，请检查网络后重试")
                        })
                    }
                }
            }

            // ── 推荐歌单横向滚动 ──
            Flickable {
                width: parent.width
                height: 96
                contentWidth: hRow.width + 20
                contentHeight: height
                flickableDirection: Flickable.HorizontalFlick
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Row {
                    id: hRow
                    x: 10
                    spacing: 8
                    Repeater {
                        model: homePage.recommendList
                        PlaylistCard {
                            title: modelData.name || ""
                            coverUrl: modelData.picUrl || ""
                            badgeText: homePage.formatPlayCount(modelData.playcount)
                            showBadge: modelData.playcount > 0
                            onClicked: if (modelData.id) homePage.openPlaylist(String(modelData.id))
                        }
                    }

                    // 空状态
                    Item {
                        visible: homePage.recommendList.length === 0
                        width: 300
                        height: 96
                        Rectangle {
                            anchors.centerIn: parent
                            width: 280
                            height: 72
                            radius: 12
                            color: Theme.bgCard
                            border.color: Theme.border
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: homePage.loadingRecommend ? "正在加载推荐歌单..." : "暂无推荐，点击右上角刷新试试"
                                color: Theme.textTertiary
                                font.pixelSize: Theme.fontSmall
                                font.family: Theme.fontFamily
                            }
                        }
                    }
                }
            }
        }
    }

    // ── 底部悬浮导航栏 ──
    Rectangle {
        id: tabBar
        x: 8
        width: parent.width - 16
        height: 30
        radius: 15
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 4
        color: Theme.withAlpha(Theme.bgSecondary, 0.97)
        border.color: Theme.border
        border.width: 1
        z: 10

        Row {
            anchors.centerIn: parent
            spacing: 3

            // 退出键
            Rectangle {
                width: 24
                height: 24
                radius: 12
                anchors.verticalCenter: parent.verticalCenter
                color: exitMouseArea.pressed ? Theme.withAlpha(Theme.primary, 0.4) : Theme.bgCard
                scale: exitMouseArea.pressed ? 0.9 : 1.0
                Behavior on scale { NumberAnimation { duration: 80 } }

                Text {
                    anchors.centerIn: parent
                    text: "×"
                    color: exitMouseArea.pressed ? "white" : Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    font.bold: true
                }
                MouseArea {
                    id: exitMouseArea
                    anchors.fill: parent
                    anchors.margins: -3
                    onClicked: homePage.backButtonClicked()
                }
            }

            Repeater {
                model: [
                    { label: "推荐", idx: 0 },
                    { label: "排行榜", idx: 1 },
                    { label: "搜索", idx: 2 },
                    { label: "我的", idx: 3 }
                ]
                TabButton {
                    width: 58
                    height: 24
                    selected: homePage.tabIndex === modelData.idx
                    text: modelData.label
                    onClicked: {
                        homePage.tabIndex = modelData.idx
                        if (modelData.idx === 0) homePage.loadRecommend()
                        else if (modelData.idx === 1) homePage.openToplist(0)
                        else if (modelData.idx === 2) homePage.openSearch()
                        else if (modelData.idx === 3) homePage.openUser()
                    }
                }
            }
        }
    }

    function loadRecommend(cb) {
        if (homePage.loadingRecommend) return
        homePage.loadingRecommend = true
        ApiClient.recommend(function(d) {
            homePage.loadingRecommend = false
            if (d && d.code === 200) {
                var list = d.recommend || d.playlists || []
                homePage.recommendList = list.slice(0, 12)
                homePage.lastRecommendDay = homePage.todayStr()
                if (cb) cb(true)
            } else {
                console.log("[home] 推荐歌单返回异常:", JSON.stringify(d))
                if (cb) cb(false)
            }
        }, function(e) {
            homePage.loadingRecommend = false
            console.log("[home] 推荐歌单加载失败:", e)
            if (cb) cb(false)
        })
    }

    Component.onCompleted: loadRecommend()
}
