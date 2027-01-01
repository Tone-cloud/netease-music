import QtQuick 2.12
import "../components"
import "../components/Format.js" as Fmt

// 歌曲评论页：B 站风格评论展示（头像 + 昵称 + 正文 + 回复引用 + 时间/点赞），
// 只读展示：最热/最新切换、点赞、分页加载；不提供写评论与回复入口。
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
    property int total: 0

    property string sortMode: "hot"      // hot | new
    property var hotList: []
    property var comments: []
    property var viewModel: []
    property bool loading: false
    property bool loadingMore: false
    property bool noMore: false
    property string loadError: ""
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

    function fmtCount(n) { return Fmt.count(n, "赞") }
    function fmtTime(ts) { return Fmt.relativeTime(ts) }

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

    // 背景
    Image {
        anchors.fill: parent
        source: Theme.bgSource(0)
        sourceSize.width: 320; sourceSize.height: 170
        smooth: false
    }

    // ── 顶栏 ──
    Rectangle {
        x: 8; y: 3; width: 28; height: 26; radius: 13
        color: backMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: Theme.cBorder
        AppIcon { anchors.centerIn: parent; size: 14; name: "chevron-left"; color: Theme.cText }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: page.backClicked()
        }
    }
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 5
        spacing: 5
        Text {
            text: "评论"
            color: Theme.cBright
            font.pixelSize: Theme.fsTitle
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
            renderType: Theme.textRender
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: page.total > 0 ? page.fmtCount(page.total) : ""
            color: Theme.cSub
            font.pixelSize: Theme.fsSub
            font.family: Theme.fontFamily
            renderType: Theme.textRender
        }
    }
    Rectangle {
        x: 258; y: 3; width: 54; height: 26; radius: 13
        color: sortMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: Theme.cBorder
        Row {
            anchors.centerIn: parent
            spacing: 3
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: page.sortMode === "hot" ? "最热" : "最新"
                color: Theme.cText
                font.pixelSize: Theme.fsSub
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 10; name: "chevron-down"; color: Theme.cOff }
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
        anchors.topMargin: 35
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2
        clip: true
        model: page.viewModel
        spacing: 0
        cacheBuffer: 500
        boundsBehavior: Flickable.StopAtBounds

        delegate: Item {
            id: row
            width: list.width
            height: bodyCol.height + 20

            // 头像
            Item {
                x: 10; y: 10
                width: 28; height: 28
                CoverArt {
                    anchors.fill: parent
                    circular: true; radius: 14
                    visible: modelData.avatar !== ""
                    source: modelData.avatar
                    fallbackA: page.avatarColors(modelData.nickname)[0]
                    fallbackB: page.avatarColors(modelData.nickname)[1]
                }
                Rectangle {
                    anchors.fill: parent
                    visible: modelData.avatar === ""
                    radius: 14
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: page.avatarColors(modelData.nickname)[0] }
                        GradientStop { position: 1.0; color: page.avatarColors(modelData.nickname)[1] }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: String(modelData.nickname || "云").charAt(0)
                        color: "#FFFFFF"
                        font.pixelSize: Theme.fsBody
                        font.weight: Font.DemiBold
                        font.family: Theme.fontFamily
                        renderType: Theme.textRender
                    }
                }
            }

            Column {
                id: bodyCol
                x: 46
                y: 10
                width: row.width - 46 - 12
                spacing: 4

                // 昵称 + 热评徽章
                Item {
                    width: parent.width
                    height: 14

                    Text {
                        id: nick
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - (hotBadge.visible ? hotBadge.width + 5 : 0)
                        text: modelData.nickname
                        color: "#D3D8E6"
                        font.pixelSize: Theme.fsSub
                        font.weight: Font.Medium
                        font.family: Theme.fontFamily
                        renderType: Theme.textRender
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                    Rectangle {
                        id: hotBadge
                        visible: modelData.hot === true
                        anchors.left: nick.right
                        anchors.leftMargin: 5
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36; height: 14; radius: 4
                        color: Theme.cRedTint
                        border.width: 1; border.color: Theme.cRedLine
                        Row {
                            anchors.centerIn: parent
                            spacing: 2
                            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 8; name: "flame"; color: Theme.cRedSoft }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "热评"
                                color: Theme.cRedSoft
                                font.pixelSize: 8
                                font.family: Theme.fontFamily
                                renderType: Theme.textRender
                            }
                        }
                    }
                }

                // 正文
                Text {
                    width: parent.width
                    text: modelData.content
                    color: Theme.cText
                    font.pixelSize: Theme.fsBody
                    font.family: Theme.fontFamily
                    renderType: Theme.textRender
                    lineHeight: 1.32
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    maximumLineCount: 6
                    elide: Text.ElideRight
                }

                // 回复引用
                Rectangle {
                    visible: modelData.replied !== null && modelData.replied !== undefined
                    width: parent.width
                    height: replyText.implicitHeight + 10
                    radius: 6
                    color: "#10131C"
                    border.width: 1; border.color: "#1E2331"
                    Rectangle {
                        x: 0; y: 5
                        width: 2; height: parent.height - 10
                        radius: 1; color: Theme.cRed
                    }
                    Text {
                        id: replyText
                        x: 8; y: 5
                        width: parent.width - 16
                        text: modelData.replied
                              ? ('<span style="color:' + String(Theme.cRedSoft) + ';">回复 @'
                                 + Fmt.escapeHtml(modelData.replied.name) + '：</span>'
                                 + Fmt.escapeHtml(modelData.replied.content))
                              : ""
                        color: Theme.cSub
                        font.pixelSize: Theme.fsCap
                        font.family: Theme.fontFamily
                        renderType: Theme.textRender
                        lineHeight: 1.25
                        wrapMode: Text.Wrap
                        textFormat: Text.StyledText
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }

                // 时间 + 点赞
                Item {
                    width: parent.width
                    height: 22

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.fmtTime(modelData.time)
                        color: Theme.cOff
                        font.pixelSize: Theme.fsCap
                        font.family: Theme.fontFamily
                        renderType: Theme.textRender
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: likeRow.width + 16
                        height: 22; radius: 11
                        color: modelData.liked ? Theme.cRedTint : Theme.cSurface2
                        border.width: 1
                        border.color: modelData.liked ? Theme.cRedLine : Theme.cBorder
                        Row {
                            id: likeRow
                            anchors.centerIn: parent
                            spacing: 3
                            AppIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 11; name: "thumbs-up"
                                color: modelData.liked ? Theme.cRedSoft : Theme.cSub
                                filled: modelData.liked
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: page.fmtCount(modelData.likedCount)
                                color: modelData.liked ? Theme.cRedSoft : Theme.cSub
                                font.pixelSize: Theme.fsCap
                                font.family: Theme.fontFamily
                                renderType: Theme.textRender
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -4
                            onClicked: page.toggleLike(modelData)
                        }
                    }
                }
            }

            // 分隔线
            Rectangle {
                x: 46
                width: row.width - 46 - 10
                height: 1
                anchors.bottom: parent.bottom
                color: Theme.cLine
            }
        }

        footer: Item {
            width: list.width
            height: page.viewModel.length > 0 ? 38 : 0
            Text {
                anchors.centerIn: parent
                text: {
                    if (page.loadingMore) return "正在加载更多…"
                    if (page.noMore) return "— 没有更多评论了 —"
                    return "点击加载更多评论"
                }
                color: page.noMore ? Theme.cOff : Theme.cSub
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                renderType: Theme.textRender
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
        anchors.verticalCenterOffset: 8
        spacing: 10
        visible: page.loading || page.loadError !== "" || (!page.loading && page.viewModel.length === 0)
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: page.width - 60
            horizontalAlignment: Text.AlignHCenter
            text: page.loading ? "正在加载评论…"
                  : (page.loadError !== "" ? page.loadError : "还没有评论")
            color: Theme.cSub
            font.pixelSize: Theme.fsBody
            font.family: Theme.fontFamily
            renderType: Theme.textRender
            wrapMode: Text.Wrap
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: page.loadError !== "" && !page.loading
            width: 76; height: 28; radius: 14
            color: retryMouse.pressed ? Theme.cSurface2 : Theme.cSurface
            border.width: 1; border.color: Theme.cBorderHi
            Text {
                anchors.centerIn: parent
                text: "点击重试"
                color: Theme.cRedSoft
                font.pixelSize: Theme.fsSub
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
            MouseArea {
                id: retryMouse
                anchors.fill: parent
                onClicked: page.reload()
            }
        }
    }
}
