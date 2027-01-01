import QtQuick 2.12
import "../components"

Rectangle {
    id: userPage
    objectName: "user"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.bgPrimary
    clip: true

    signal backClicked()
    signal openPlaylist(string id)
    signal openLocal()
    signal openLogin()
    signal logout()
    signal toggleOfflineMode(bool on)

    property var userInfo: null
    property var userDetail: null
    property var userLevel: null
    property var userPlaylists: []
    property bool loading: false
    property bool offlineMode: false
    property string loadedUid: ""

    readonly property bool isLoggedIn: userPage.userInfo !== null
    readonly property string vipLabel: {
        var t = 0, lv = 0, redLv = 0, assoc = false
        if (userPage.userDetail) {
            var p = userPage.userDetail.profile || {}
            t = p.vipType || 0
            lv = p.redVipLevel || 0
            var r = p.vipRights || {}
            assoc = !!r.associator
            redLv = r.redVipLevel || 0
            if (!t && userPage.userDetail.account) t = userPage.userDetail.account.vipType || 0
        }
        if (!t && userPage.userInfo) t = userPage.userInfo.vipType || 0
        if (t >= 12) return "黑胶SVIP"
        if (t > 0 || lv > 0 || redLv > 0 || assoc) return "黑胶VIP"
        return ""
    }
    readonly property bool isVip: userPage.vipLabel.length > 0
    readonly property int followsCount: userPage.userDetail && userPage.userDetail.profile ? (userPage.userDetail.profile.follows || 0) : 0
    readonly property int followedsCount: userPage.userDetail && userPage.userDetail.profile ? (userPage.userDetail.profile.followeds || 0) : 0
    readonly property int listenCount: userPage.userLevel ? (userPage.userLevel.listenSongs || 0) : 0

    // ══════════════════════════════════════════════
    // 未登录：网易云红品牌欢迎页
    // ══════════════════════════════════════════════
    Rectangle {
        anchors.fill: parent
        visible: !userPage.isLoggedIn
        z: 0
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: "#D23C3C" }
            GradientStop { position: 0.55; color: "#A72020" }
            GradientStop { position: 1.0; color: "#651212" }
        }

        // 背景装饰圆
        Rectangle {
            width: 190
            height: 190
            radius: 95
            color: "#14FFFFFF"
            anchors.right: parent.right
            anchors.rightMargin: -70
            anchors.top: parent.top
            anchors.topMargin: -70
        }
        Rectangle {
            width: 110
            height: 110
            radius: 55
            color: "#12FFFFFF"
            anchors.left: parent.left
            anchors.leftMargin: -50
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -40
        }

        TopBar {
            z: 2
            showBack: true
            title: "我的"
            titleColor: "white"
            onBackClicked: userPage.backClicked()

            // 覆盖顶部栏的分割线为半透明白
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: "#33FFFFFF"
                z: -1
            }
        }

        // 黑胶唱片品牌图标
        Item {
            id: heroDisc
            x: 24
            y: 62
            width: 68
            height: 68

            Rectangle {
                anchors.fill: parent
                radius: 34
                color: "#F7F2F2"
                border.color: "#40FFFFFF"
                border.width: 3
            }
            Rectangle {
                anchors.centerIn: parent
                width: 56
                height: 56
                radius: 28
                color: "#17171C"
            }
            Rectangle {
                anchors.centerIn: parent
                width: 44
                height: 44
                radius: 22
                color: "transparent"
                border.color: "#33FFFFFF"
                border.width: 1
            }
            Rectangle {
                anchors.centerIn: parent
                width: 36
                height: 36
                radius: 18
                color: "transparent"
                border.color: "#26FFFFFF"
                border.width: 1
            }
            Rectangle {
                anchors.centerIn: parent
                width: 24
                height: 24
                radius: 12
                color: "#D23C3C"
                Text {
                    anchors.centerIn: parent
                    text: "♪"
                    color: "white"
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: 4
                height: 4
                radius: 2
                color: "#F7F2F2"
            }
        }

        // 文字与登录按钮
        Column {
            x: 104
            y: 52
            width: 204
            spacing: 4

            Text {
                text: "网易云音乐"
                color: "white"
                font.pixelSize: Theme.fontLarge
                font.bold: true
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            Text {
                text: "登录后同步歌单与每日推荐"
                color: "#D9FFFFFF"
                font.pixelSize: Theme.fontTiny
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }

            Rectangle {
                id: loginBtn
                width: 152
                height: 32
                radius: 16
                color: loginMouse.pressed ? "#F2F2F2" : "white"
                scale: loginMouse.pressed ? 0.96 : 1.0
                Behavior on scale { NumberAnimation { duration: 80 } }

                Text {
                    anchors.centerIn: parent
                    text: "立即登录 / 注册"
                    color: Theme.primaryDark
                    font.pixelSize: Theme.fontBody
                    font.bold: true
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                MouseArea {
                    id: loginMouse
                    anchors.fill: parent
                    anchors.margins: -3
                    onClicked: userPage.openLogin()
                }
            }

            Text {
                text: "支持扫码登录 · 短信验证码登录"
                color: "#B8FFFFFF"
                font.pixelSize: Theme.fontTiny
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
        }

        Text {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8
            anchors.horizontalCenter: parent.horizontalCenter
            text: "听见好时光 · 发现你的音乐世界"
            color: "#80FFFFFF"
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
    }

    // ══════════════════════════════════════════════
    // 已登录：个人中心
    // ══════════════════════════════════════════════
    TopBar {
        visible: userPage.isLoggedIn
        title: "我的"
        subtitle: userPage.offlineMode ? "离线模式 · 缓存数据" : "个人中心"
        onBackClicked: userPage.backClicked()
    }

    Flickable {
        visible: userPage.isLoggedIn
        anchors.top: parent.top
        anchors.topMargin: Theme.titleBarHeight
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentWidth: width
        contentHeight: loggedCol.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: loggedCol
            x: 8
            width: parent.width - 16
            spacing: 8
            topPadding: 6
            bottomPadding: 10

            // ── 用户信息卡片 ──
            Rectangle {
                width: parent.width
                height: 80
                radius: 14
                color: Theme.bgCard
                border.color: Theme.border
                border.width: 1
                clip: true

                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#2B171B" }
                    GradientStop { position: 0.45; color: "#1A1B23" }
                    GradientStop { position: 1.0; color: "#181A22" }
                }

                Rectangle {
                    width: 110
                    height: 110
                    radius: 55
                    color: "#16FFFFFF"
                    anchors.right: parent.right
                    anchors.rightMargin: -36
                    anchors.top: parent.top
                    anchors.topMargin: -36
                }

                Row {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    // 头像
                    Rectangle {
                        width: 50
                        height: 50
                        radius: 25
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.bgTertiary
                        border.color: Theme.primary
                        border.width: 2
                        clip: true

                        Image {
                            id: avatarImage
                            anchors.fill: parent
                            source: userPage.userInfo ? (userPage.userInfo.avatarUrl || userPage.userInfo.avatarImgUrl || "") : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            sourceSize.width: 100
                            sourceSize.height: 100
                        }
                        Text {
                            anchors.centerIn: parent
                            text: userPage.userInfo && userPage.userInfo.nickname ? userPage.userInfo.nickname.charAt(0) : "U"
                            color: Theme.textSecondary
                            font.pixelSize: Theme.fontMedium
                            font.bold: true
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                            visible: !avatarImage.status || avatarImage.status === Image.Error
                        }
                    }

                    // 昵称 / 徽标 / 签名 / 统计
                    Column {
                        width: parent.width - 60
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Row {
                            width: parent.width
                            spacing: 5

                            Text {
                                width: parent.width
                                       - (levelBadge.visible ? levelBadge.width + 5 : 0)
                                       - (vipBadge.visible ? vipBadge.width + 5 : 0)
                                text: userPage.userInfo ? userPage.userInfo.nickname : ""
                                color: Theme.textPrimary
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Rectangle {
                                id: levelBadge
                                visible: userPage.userLevel && userPage.userLevel.level > 0
                                width: levelText.width + 10
                                height: 15
                                radius: 7
                                color: Theme.redSoft
                                border.color: Theme.redLine
                                border.width: 1
                                anchors.verticalCenter: parent.verticalCenter
                                Text {
                                    id: levelText
                                    anchors.centerIn: parent
                                    text: "Lv." + (userPage.userLevel ? userPage.userLevel.level : 0)
                                    color: Theme.primaryLight
                                    font.pixelSize: Theme.fontTiny
                                    font.family: Theme.fontFamily
                                    font.hintingPreference: Theme.textHinting
                                    renderType: Theme.textRender
                                    font.bold: true
                                }
                            }

                            Rectangle {
                                id: vipBadge
                                visible: userPage.isVip
                                width: vipText.width + 10
                                height: 15
                                radius: 7
                                color: "#3A2E16"
                                border.color: Theme.gold
                                border.width: 1
                                anchors.verticalCenter: parent.verticalCenter
                                Text {
                                    id: vipText
                                    anchors.centerIn: parent
                                    text: userPage.vipLabel
                                    color: Theme.gold
                                    font.pixelSize: Theme.fontTiny
                                    font.family: Theme.fontFamily
                                    font.hintingPreference: Theme.textHinting
                                    renderType: Theme.textRender
                                    font.bold: true
                                }
                            }
                        }

                        Text {
                            text: userPage.userDetail && userPage.userDetail.profile
                                  ? (userPage.userDetail.profile.signature || "这个人很懒，什么都没写")
                                  : "加载中..."
                            color: Theme.textSecondary
                            font.pixelSize: Theme.fontTiny
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                            elide: Text.ElideRight
                            width: parent.width
                            maximumLineCount: 1
                        }

                        Row {
                            width: parent.width
                            spacing: 8

                            Text {
                                text: "关注 " + userPage.followsCount
                                color: Theme.textTertiary
                                font.pixelSize: Theme.fontTiny
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                            Text {
                                text: "粉丝 " + userPage.followedsCount
                                color: Theme.textTertiary
                                font.pixelSize: Theme.fontTiny
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                            Text {
                                text: "听歌 " + userPage.listenCount + " 首"
                                color: Theme.textTertiary
                                font.pixelSize: Theme.fontTiny
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                        }
                    }
                }
            }

            // ── 快捷操作 ──
            Row {
                width: parent.width
                spacing: 8

                // 本地音乐
                Rectangle {
                    width: (parent.width - 16) / 3
                    height: 40
                    radius: 12
                    color: localMouse.pressed ? Theme.bgCardHover : Theme.bgCard
                    border.color: Theme.border
                    border.width: 1
                    Row {
                        anchors.centerIn: parent
                        spacing: 5
                        Rectangle {
                            width: 22
                            height: 22
                            radius: 7
                            color: Theme.withAlpha(Theme.primary, 0.2)
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                anchors.centerIn: parent
                                text: "♪"
                                color: Theme.primaryLight
                                font.pixelSize: Theme.fontSmall
                                font.bold: true
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "本地音乐"
                            color: Theme.textPrimary
                            font.pixelSize: Theme.fontTiny
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                        }
                    }
                    MouseArea {
                        id: localMouse
                        anchors.fill: parent
                        anchors.margins: -2
                        onClicked: userPage.openLocal()
                    }
                }

                // 离线模式
                Rectangle {
                    width: (parent.width - 16) / 3
                    height: 40
                    radius: 12
                    color: offMouse.pressed ? Theme.bgCardHover : Theme.bgCard
                    border.color: userPage.offlineMode ? Theme.warning : Theme.border
                    border.width: userPage.offlineMode ? 1.5 : 1
                    Row {
                        anchors.centerIn: parent
                        spacing: 5
                        Rectangle {
                            width: 22
                            height: 22
                            radius: 7
                            anchors.verticalCenter: parent.verticalCenter
                            color: userPage.offlineMode ? Theme.withAlpha(Theme.warning, 0.25)
                                                        : Theme.withAlpha(Theme.primary, 0.2)
                            Text {
                                anchors.centerIn: parent
                                text: "离"
                                color: userPage.offlineMode ? Theme.warning : Theme.primaryLight
                                font.pixelSize: Theme.fontTiny
                                font.bold: true
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: userPage.offlineMode ? "离线中" : "离线模式"
                            color: userPage.offlineMode ? Theme.warning : Theme.textPrimary
                            font.pixelSize: Theme.fontTiny
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                        }
                    }
                    MouseArea {
                        id: offMouse
                        anchors.fill: parent
                        anchors.margins: -2
                        onClicked: userPage.toggleOfflineMode(!userPage.offlineMode)
                    }
                }

                // 退出登录
                Rectangle {
                    width: (parent.width - 16) / 3
                    height: 40
                    radius: 12
                    color: logoutMouse.pressed ? Theme.withAlpha(Theme.error, 0.25) : Theme.bgCard
                    border.color: Theme.withAlpha(Theme.error, 0.35)
                    border.width: 1
                    Row {
                        anchors.centerIn: parent
                        spacing: 5
                        Rectangle {
                            width: 22
                            height: 22
                            radius: 7
                            color: Theme.withAlpha(Theme.error, 0.16)
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                anchors.centerIn: parent
                                text: "↩"
                                color: Theme.error
                                font.pixelSize: Theme.fontSmall
                                font.bold: true
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "退出登录"
                            color: Theme.error
                            font.pixelSize: Theme.fontTiny
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                        }
                    }
                    MouseArea {
                        id: logoutMouse
                        anchors.fill: parent
                        anchors.margins: -2
                        onClicked: userPage.logout()
                    }
                }
            }

            // ── 我的歌单 ──
            Item {
                width: parent.width
                height: 22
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
                    text: "我的歌单"
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    text: userPage.userPlaylists.length + " 个"
                    color: Theme.textTertiary
                    font.pixelSize: Theme.fontTiny
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }

            Column {
                width: parent.width
                spacing: 5

                Repeater {
                    model: userPage.userPlaylists
                    Rectangle {
                        width: parent.width
                        height: 38
                        radius: 10
                        color: plMouse.pressed ? Theme.bgCardHover : Theme.bgCard
                        border.color: Theme.border
                        border.width: 1
                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 8
                            Rectangle {
                                width: 28
                                height: 28
                                radius: 7
                                clip: true
                                color: Theme.bgTertiary
                                anchors.verticalCenter: parent.verticalCenter
                                Image {
                                    anchors.fill: parent
                                    source: modelData.coverImgUrl || modelData.picUrl || ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: true
                                    sourceSize.width: 56
                                    sourceSize.height: 56
                                }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 28 - 8 - 12
                                text: modelData.name
                                color: Theme.textSecondary
                                font.pixelSize: Theme.fontSmall
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "›"
                                color: Theme.textTertiary
                                font.pixelSize: Theme.fontMedium
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                        }
                        MouseArea {
                            id: plMouse
                            anchors.fill: parent
                            onClicked: userPage.openPlaylist(modelData.id)
                        }
                    }
                }

                Item {
                    visible: userPage.userPlaylists.length === 0
                    width: parent.width
                    height: 44
                    Rectangle {
                        anchors.fill: parent
                        radius: 10
                        color: Theme.bgCard
                        border.color: Theme.border
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: userPage.loading ? "正在加载歌单..." : "还没有歌单"
                            color: Theme.textTertiary
                            font.pixelSize: Theme.fontTiny
                            font.family: Theme.fontFamily
                            font.hintingPreference: Theme.textHinting
                            renderType: Theme.textRender
                        }
                    }
                }
            }
        }
    }

    // ── 数据加载 ──
    function loadUserPlaylists() {
        if (!userPage.userInfo || !userPage.userInfo.userId) return
        userPage.loading = true
        ApiClient.userPlaylist(userPage.userInfo.userId, function(d) {
            userPage.loading = false
            if (d && d.code === 200 && d.playlist) {
                var list = []
                for (var i = 0; i < Math.min(d.playlist.length, 20); i++) {
                    list.push({
                        id: d.playlist[i].id,
                        name: d.playlist[i].name,
                        coverImgUrl: d.playlist[i].coverImgUrl || d.playlist[i].picUrl || ""
                    })
                }
                userPage.userPlaylists = list
            }
        }, function(e) { userPage.loading = false })
    }

    function loadUserDetail() {
        if (!userPage.userInfo || !userPage.userInfo.userId) return
        var uid = userPage.userInfo.userId
        ApiClient.userDetail(uid, function(d) {
            if (d && d.code === 200) userPage.userDetail = d
        }, function(e) { console.log("[user] detail error:", e) })
        ApiClient.userLevel(function(d) {
            if (d && d.code === 200 && d.data) userPage.userLevel = d.data
        }, function(e) { console.log("[user] level error:", e) })
    }

    function ensureLoaded() {
        if (!userPage.userInfo || !userPage.userInfo.userId) return
        var uid = String(userPage.userInfo.userId)
        if (userPage.loadedUid === uid) return
        userPage.loadedUid = uid
        loadUserPlaylists()
        loadUserDetail()
    }

    onUserInfoChanged: {
        if (!userPage.userInfo) {
            userPage.loadedUid = ""
            userPage.userDetail = null
            userPage.userLevel = null
            userPage.userPlaylists = []
            return
        }
        ensureLoaded()
    }

    Component.onCompleted: ensureLoaded()
}
