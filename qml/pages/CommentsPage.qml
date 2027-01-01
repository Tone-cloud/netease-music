import QtQuick 2.12
import "../components"

// 歌曲评论页：热评/最新切换、点赞、回复预览、发评论/回复、分页加载
Rectangle {
    id: page
    objectName: "comments"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.cBg
    clip: true

    signal backClicked()
    signal commentCountChanged(int total)
    signal toastMessage(string msg)

    property string songId: ""
    property string songName: ""
    property string artist: ""
    property bool isLoggedIn: false
    property string userNickname: "云村听友"
    property string userAvatar: ""
    property int total: 0

    property string sortMode: "hot"      // hot | new
    property var hotList: []
    property var comments: []
    property var viewModel: []
    property bool loading: false
    property bool loadingMore: false
    property bool noMore: false
    property string loadError: ""
    property var replyTarget: null
    property int pageSize: 20

    readonly property var avatarPalette: [
        ["#F0A35C", "#C9563A"], ["#7B62B8", "#3B2F7A"], ["#4C8FD6", "#234B7A"],
        ["#4FAF7F", "#1F5E42"], ["#D96B7A", "#7A2F42"], ["#C79B4B", "#6E4A1B"]
    ]

    Component.onCompleted: reload()
    onSongIdChanged: reload()

    function hashOf(str) {
        var h = 0
        var s = String(str || "")
        for (var i = 0; i < s.length; ++i) h = (h * 31 + s.charCodeAt(i)) % 100000
        return h
    }

    function avatarColors(nick) {
        return page.avatarPalette[page.hashOf(nick) % page.avatarPalette.length]
    }

    function fmtCount(n) {
        var v = Number(n || 0)
        if (v <= 0) return "赞"
        if (v >= 100000000) return (v / 100000000).toFixed(1) + "亿"
        if (v >= 10000) {
            var s = (v / 10000).toFixed(1)
            if (s.charAt(s.length - 1) === "0") s = s.substring(0, s.length - 2)
            return s + "万"
        }
        return String(v)
    }

    function fmtTime(ts) {
        var t = Number(ts || 0)
        if (t <= 0) return ""
        var diff = Date.now() - t
        if (diff < 0) diff = 0
        var min = Math.floor(diff / 60000)
        if (min < 1) return "刚刚"
        if (min < 60) return min + "分钟前"
        var hr = Math.floor(min / 60)
        if (hr < 24) return hr + "小时前"
        var day = Math.floor(hr / 24)
        if (day < 7) return day + "天前"
        var d = new Date(t)
        return (d.getMonth() + 1) + "-" + d.getDate()
    }

    function mapComment(c, isHot) {
        if (!c) return null
        var u = c.user || {}
        var replied = null
        if (c.beReplied && c.beReplied.length > 0 && c.beReplied[0]) {
            var r = c.beReplied[0]
            replied = {
                name: (r.user && r.user.nickname) ? r.user.nickname : "用户",
                content: r.content || ""
            }
        }
        var idStr = String(c.commentId)
        return {
            commentId: idStr,
            content: c.content || "",
            time: c.time || 0,
            liked: c.liked === true,
            likedCount: c.likedCount || 0,
            nickname: u.nickname || "云村用户",
            avatar: u.avatarUrl || "",
            hot: isHot,
            replied: replied,
            replyCount: c.replyCount || 0
        }
    }

    function rebuildView() {
        var out = []
        var seen = {}
        if (page.sortMode === "hot") {
            for (var i = 0; i < page.hotList.length; ++i) {
                var h = page.hotList[i]
                if (!seen[h.commentId]) {
                    seen[h.commentId] = true
                    out.push(h)
                }
            }
            for (var j = 0; j < page.comments.length; ++j) {
                var c = page.comments[j]
                if (!seen[c.commentId]) {
                    seen[c.commentId] = true
                    out.push(c)
                }
            }
        } else {
            for (var k = 0; k < page.comments.length; ++k) {
                var n = page.comments[k]
                n.hot = false
                out.push(n)
            }
        }
        page.viewModel = out
    }

    function reload() {
        page.comments = []
        page.hotList = []
        page.viewModel = []
        page.noMore = false
        page.loadError = ""
        page.replyTarget = null
        page.loading = false
        page.loadingMore = false
        if (!page.songId) {
            page.loadError = "缺少歌曲"
            return
        }
        page.loading = true
        ApiClient.comments(page.songId, 0, page.pageSize, 0, function(d) {
            page.loading = false
            if (!d || d.code !== 200) {
                page.loadError = (d && (d.msg || d.message)) || "加载评论失败"
                return
            }
            page.total = d.total || 0
            page.commentCountChanged(page.total)
            var hots = d.hotComments || []
            var hl = []
            for (var i = 0; i < hots.length; ++i) {
                var m = page.mapComment(hots[i], true)
                if (m) hl.push(m)
            }
            page.hotList = hl
            page.appendRaw(d.comments || [])
            page.rebuildView()
        }, function(e) {
            page.loading = false
            page.loadError = String(e || "加载评论失败")
        })
    }

    function appendRaw(rawList) {
        var existing = {}
        for (var i = 0; i < page.comments.length; ++i) existing[page.comments[i].commentId] = true
        var added = 0
        for (var j = 0; j < rawList.length; ++j) {
            var m = page.mapComment(rawList[j], false)
            if (m && !existing[m.commentId]) {
                existing[m.commentId] = true
                page.comments.push(m)
                added += 1
            }
        }
        if (rawList.length < page.pageSize || added === 0) page.noMore = true
    }

    function loadMore() {
        if (page.loading || page.loadingMore || page.noMore || !page.songId) return
        page.loadingMore = true
        ApiClient.comments(page.songId, page.comments.length, page.pageSize, 0, function(d) {
            page.loadingMore = false
            if (!d || d.code !== 200) return
            if (d.total !== undefined) {
                page.total = d.total
                page.commentCountChanged(page.total)
            }
            page.appendRaw(d.comments || [])
            page.rebuildView()
            if (d.more === false) page.noMore = true
        }, function(e) {
            page.loadingMore = false
        })
    }

    function toggleSort() {
        page.sortMode = page.sortMode === "hot" ? "new" : "hot"
        page.rebuildView()
    }

    function findComment(idStr) {
        for (var i = 0; i < page.hotList.length; ++i)
            if (page.hotList[i].commentId === idStr) return page.hotList[i]
        for (var j = 0; j < page.comments.length; ++j)
            if (page.comments[j].commentId === idStr) return page.comments[j]
        return null
    }

    function toggleLike(item) {
        if (!page.isLoggedIn) {
            page.toastMessage("请先登录后再点赞")
            return
        }
        var idStr = String(item.commentId)
        var target = page.findComment(idStr)
        if (!target) return
        var next = !target.liked
        var oldCount = target.likedCount
        target.liked = next
        target.likedCount = Math.max(0, oldCount + (next ? 1 : -1))
        page.rebuildView()
        ApiClient.commentLike(page.songId, idStr, next, function(d) {
            if (!d || (d.code !== 200 && d.code !== undefined && d.code !== 0)) {
                target.liked = !next
                target.likedCount = oldCount
                page.rebuildView()
                page.toastMessage("点赞失败，请稍后重试")
            }
        }, function(e) {
            target.liked = !next
            target.likedCount = oldCount
            page.rebuildView()
            page.toastMessage("点赞失败：" + e)
        })
    }

    function startReply(item) {
        page.replyTarget = { commentId: String(item.commentId), nickname: item.nickname }
    }

    function clearReply() { page.replyTarget = null }

    function sendComment(raw) {
        var text = String(raw || "").trim()
        if (!text) return
        if (!page.isLoggedIn) {
            page.toastMessage("请先登录后再评论")
            return
        }
        if (!page.songId) return
        var target = page.replyTarget
        ApiClient.commentPost(page.songId, text, target ? target.commentId : "0", function(d) {
            if (d && d.code === 200) {
                var created = d.comment || (d.data && d.data.comment) || null
                var mapped = null
                if (created) {
                    mapped = page.mapComment(created, false)
                    if (mapped) {
                        mapped.nickname = page.userNickname || mapped.nickname
                        if (page.userAvatar) mapped.avatar = page.userAvatar
                        mapped.liked = false
                        mapped.likedCount = 0
                        mapped.hot = false
                        mapped.time = mapped.time || Date.now()
                    }
                }
                if (!mapped) {
                    mapped = {
                        commentId: "local-" + Date.now(), content: text, time: Date.now(),
                        liked: false, likedCount: 0, nickname: page.userNickname || "我",
                        avatar: page.userAvatar || "", hot: false, replied: null, replyCount: 0
                    }
                }
                page.comments.unshift(mapped)
                page.total = page.total + 1
                page.commentCountChanged(page.total)
                page.replyTarget = null
                page.rebuildView()
                page.toastMessage(target ? "回复成功" : "评论成功")
            } else {
                var m = (d && (d.msg || d.message)) || "发送失败"
                page.toastMessage("发送失败：" + m)
            }
        }, function(e) {
            page.toastMessage("发送失败：" + e)
        })
    }

    VirtualKeyboardInput {
        id: keyboard
        onAccepted: function(content) { page.sendComment(content) }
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
        x: 5; y: 2; width: 24; height: 20; radius: 10
        color: backMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: Theme.cBorder
        AppIcon { anchors.centerIn: parent; size: 12; name: "chevron-left"; color: Theme.cText }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: page.backClicked()
        }
    }
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 6
        spacing: 4
        Text {
            text: "评论"
            color: Theme.cBright
            font.pixelSize: 11
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
        }
        Text {
            text: page.total > 0 ? page.fmtCount(page.total) : ""
            color: Theme.cSub
            font.pixelSize: 9
            font.family: Theme.fontFamily
            topPadding: 2
        }
    }
    Rectangle {
        x: 281; y: 2; width: 34; height: 20; radius: 10
        color: sortMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: Theme.cBorder
        Row {
            anchors.centerIn: parent
            spacing: 1
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: page.sortMode === "hot" ? "最热" : "最新"
                color: Theme.cSub
                font.pixelSize: 9
                font.family: Theme.fontFamily
            }
            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 8; name: "chevron-down"; color: Theme.cOff }
        }
        MouseArea {
            id: sortMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: page.toggleSort()
        }
    }

    // ── 评论列表 ──
    ListView {
        id: list
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: 26
        anchors.bottom: writeBar.top
        anchors.bottomMargin: 4
        clip: true
        model: page.viewModel
        spacing: 6
        cacheBuffer: 400
        boundsBehavior: Flickable.StopAtBounds

        header: Item { width: 1; height: 2 }

        delegate: Item {
            id: row
            width: list.width
            height: card.height + 0

            Rectangle {
                id: card
                x: 8
                width: parent.width - 16
                height: col.height + 12
                radius: 10
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#1A1D27" }
                    GradientStop { position: 1.0; color: "#12141C" }
                }
                border.width: 1; border.color: "#272B38"
            }

            // 头像
            Item {
                x: 8 + 8; y: 6
                width: 24; height: 24
                CoverArt {
                    anchors.fill: parent
                    circular: true; radius: 12
                    visible: modelData.avatar !== ""
                    source: modelData.avatar
                    fallbackA: page.avatarColors(modelData.nickname)[0]
                    fallbackB: page.avatarColors(modelData.nickname)[1]
                }
                Rectangle {
                    anchors.fill: parent
                    visible: modelData.avatar === ""
                    radius: 12
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: page.avatarColors(modelData.nickname)[0] }
                        GradientStop { position: 1.0; color: page.avatarColors(modelData.nickname)[1] }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: String(modelData.nickname || "云").charAt(0)
                        color: "#FFFFFF"
                        font.pixelSize: 9
                        font.weight: Font.Medium
                        font.family: Theme.fontFamily
                    }
                }
            }

            Column {
                id: col
                x: 8 + 38
                y: 6
                width: card.width - 46
                spacing: 4

                // 昵称 + 热评徽章 + 时间
                Item {
                    width: parent.width
                    height: 13

                    Text {
                        id: nick
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - (hotBadge.visible ? 38 : 0) - 46
                        text: modelData.nickname
                        color: Theme.cBright
                        font.pixelSize: 9
                        font.weight: Font.Medium
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                    Rectangle {
                        id: hotBadge
                        visible: modelData.hot === true
                        anchors.left: nick.right
                        anchors.leftMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        width: 32; height: 13; radius: 3
                        color: Theme.cRedTint
                        border.width: 1; border.color: Theme.cRedLine
                        Row {
                            anchors.centerIn: parent
                            spacing: 2
                            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 7; name: "flame"; color: Theme.cRedSoft }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "热评"
                                color: Theme.cRedSoft
                                font.pixelSize: 6
                                font.family: Theme.fontFamily
                            }
                        }
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.fmtTime(modelData.time)
                        color: Theme.cOff
                        font.pixelSize: 8
                        font.family: Theme.fontFamily
                    }
                }

                // 正文
                Text {
                    width: parent.width
                    text: modelData.content
                    color: Theme.cText
                    font.pixelSize: 10
                    lineHeight: 1.25
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    maximumLineCount: 6
                    elide: Text.ElideRight
                }

                // 回复预览
                Rectangle {
                    visible: modelData.replied !== null && modelData.replied !== undefined
                    width: parent.width; height: 16; radius: 6
                    color: "#0E1017"; border.width: 1; border.color: "#1E222D"
                    Text {
                        x: 7
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - (replyCountText.visible ? 52 : 14)
                        text: modelData.replied
                              ? (modelData.replied.name + "：" + modelData.replied.content)
                              : ""
                        color: Theme.cSub
                        font.pixelSize: 8
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                    Text {
                        id: replyCountText
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        visible: (modelData.replyCount || 0) > 0
                        text: (modelData.replyCount || 0) + " 条 ›"
                        color: Theme.cRedSoft
                        font.pixelSize: 7
                        font.family: Theme.fontFamily
                    }
                }

                // 点赞 / 回复
                Item {
                    width: parent.width; height: 14

                    Rectangle {
                        x: 0; y: 0; width: 54; height: 14; radius: 7
                        color: modelData.liked ? Theme.cRedTint : Theme.cSurface2
                        border.width: 1
                        border.color: modelData.liked ? Theme.cRedLine : Theme.cBorder
                        Row {
                            anchors.centerIn: parent
                            spacing: 3
                            AppIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 9; name: "thumbs-up"
                                color: modelData.liked ? Theme.cRed : Theme.cSub
                                filled: modelData.liked
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: page.fmtCount(modelData.likedCount)
                                color: modelData.liked ? Theme.cRedSoft : Theme.cSub
                                font.pixelSize: 8
                                font.family: Theme.fontFamily
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -3
                            onClicked: page.toggleLike(modelData)
                        }
                    }

                    Rectangle {
                        x: 58; y: 0; width: 46; height: 14; radius: 7
                        color: Theme.cSurface2
                        border.width: 1; border.color: Theme.cBorder
                        Row {
                            anchors.centerIn: parent
                            spacing: 3
                            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 9; name: "message"; color: Theme.cSub }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "回复"
                                color: Theme.cSub
                                font.pixelSize: 8
                                font.family: Theme.fontFamily
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -3
                            onClicked: page.startReply(modelData)
                        }
                    }
                }
            }
        }

        footer: Item {
            width: list.width
            height: 24
            Text {
                anchors.centerIn: parent
                text: {
                    if (page.loadingMore) return "正在加载更多…"
                    if (page.noMore) return page.viewModel.length > 0 ? "没有更多评论了" : ""
                    return "点击加载更多评论"
                }
                color: Theme.cOff
                font.pixelSize: 8
                font.family: Theme.fontFamily
            }
            MouseArea {
                anchors.fill: parent
                enabled: !page.loadingMore && !page.noMore && page.viewModel.length > 0 && !page.loading
                onClicked: page.loadMore()
            }
        }
    }

    // 状态占位
    Column {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 6
        spacing: 6
        visible: page.loading || page.loadError !== "" || (!page.loading && page.viewModel.length === 0)
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: page.loading ? "正在加载评论…"
                  : (page.loadError !== "" ? page.loadError : "还没有评论，来抢沙发吧")
            color: Theme.cOff
            font.pixelSize: 9
            font.family: Theme.fontFamily
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: page.loadError !== "" && !page.loading
            width: 50; height: 18; radius: 9
            color: Theme.cSurface2
            border.width: 1; border.color: Theme.cBorder
            Text {
                anchors.centerIn: parent
                text: "点击重试"
                color: Theme.cRedSoft
                font.pixelSize: 8
                font.family: Theme.fontFamily
            }
            MouseArea {
                anchors.fill: parent
                onClicked: page.reload()
            }
        }
    }

    // ── 底部写评论栏 ──
    Rectangle {
        id: writeBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 22
        color: "#0C0E14"
        Rectangle { width: parent.width; height: 1; color: Theme.cLine }

        Rectangle {
            id: inputBox
            x: 8; y: 3; width: 268; height: 16; radius: 8
            color: Theme.cSurface2
            border.width: 1; border.color: Theme.cBorder
            Text {
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - (clearReplyBtn.visible ? 36 : 20)
                text: page.replyTarget
                      ? ("回复 @" + page.replyTarget.nickname + "：说点什么…")
                      : "说点什么…"
                color: Theme.cOff
                font.pixelSize: 9
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            MouseArea {
                anchors.fill: parent
                onClicked: keyboard.open("")
            }
        }
        Rectangle {
            id: clearReplyBtn
            visible: page.replyTarget !== null
            x: 258; y: 5; width: 14; height: 14; radius: 7
            color: Theme.cSurface
            Text {
                anchors.centerIn: parent
                text: "×"
                color: Theme.cSub
                font.pixelSize: 10
                font.family: Theme.fontFamily
            }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -3
                onClicked: page.clearReply()
            }
        }
        Rectangle {
            x: 282; y: 2; width: 30; height: 18; radius: 9
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "#F05A50" }
                GradientStop { position: 1.0; color: "#C7362E" }
            }
            scale: sendMouse.pressed ? 0.92 : 1.0
            Behavior on scale { NumberAnimation { duration: 80 } }
            AppIcon { anchors.centerIn: parent; size: 10; name: "send"; color: "#FFFFFF" }
            MouseArea {
                id: sendMouse
                anchors.fill: parent
                anchors.margins: -2
                onClicked: keyboard.open("")
            }
        }
    }
}
