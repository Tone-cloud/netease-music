import QtQuick 2.12
import "../components"
import "../components/Format.js" as Fmt

// 歌曲评论页：B 站风格评论展示（头像 + 昵称 + 正文 + 回复引用 + 时间/点赞），
// 只读展示：最热/最新切换、点赞、分页加载；不提供写评论与回复入口。
// 加载优化：头像由 C++ 图片加载器 image://netease 异步加载（线程池 + 内存/磁盘缓存）；骨架占位与精简 cacheBuffer。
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

    // 弱网 / 失败提示：请求超过 5 秒仍未返回时切换为明确的弱网提示 + 重试；
    // 每次重试递增 token，旧请求的回调直接丢弃，避免弱网下旧结果覆盖新结果。
    property bool slow: false
    property bool loadMoreSlow: false
    property string loadMoreError: ""
    property int requestToken: 0
    readonly property bool canRetrySlow: loading && slow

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

    // 把底层网络异常归类成用户能理解的提示（其余保留原文）
    function friendlyError(e) {
        var s = String(e === undefined || e === null ? "" : e)
        var low = s.toLowerCase()
        if (low.indexOf("timeout") >= 0 || low.indexOf("timed out") >= 0
                || low.indexOf("network") >= 0 || low.indexOf("connection") >= 0
                || low.indexOf("host") >= 0 || low.indexOf("ssl") >= 0
                || low.indexOf("offline") >= 0 || low.indexOf("refused") >= 0
                || low.indexOf("reset") >= 0 || low.indexOf("proxy") >= 0
                || low.indexOf("unreachable") >= 0
                || s.indexOf("断开") >= 0 || s.indexOf("超时") >= 0 || s.indexOf("网络") >= 0)
            return "网络不给力，请检查 WiFi 或稍后重试"
        if (s === "" || s === "undefined") return "评论加载失败，请稍后重试"
        return s
    }

    function resetListState() {
        page.comments = []
        page.hotList = []
        page.viewModel = []
        page.noMore = false
        page.loadError = ""
        page.loadingMore = false
        page.loadMoreError = ""
        page.slow = false
        page.loadMoreSlow = false
        loadMoreSlowTimer.stop()
    }

    // 网络类错误用断网图标，其余用警告图标
    function errorIcon(msg) {
        var s = String(msg || "")
        if (s.indexOf("网络") >= 0 || s.indexOf("WiFi") >= 0 || s.indexOf("网") >= 0) return "wifi-off"
        return "alert-triangle"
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
        page.requestToken += 1
        var token = page.requestToken
        page.loading = false
        page.resetListState()
        slowTimer.stop()
        page.total = 0
        if (!page.songId) {
            page.loadError = "缺少歌曲信息"
            return
        }
        page.loading = true
        slowTimer.restart()
        ApiClient.comments(page.songId, 0, page.pageSize, 0, function(d) {
            if (token !== page.requestToken) return
            slowTimer.stop()
            page.slow = false
            page.loading = false
            if (!d || d.code !== 200) {
                var msg = (d && (d.msg || d.message)) || ""
                page.loadError = msg !== "" ? page.friendlyError(msg) : "评论加载失败，请稍后重试"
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
            if (token !== page.requestToken) return
            slowTimer.stop()
            page.slow = false
            page.loading = false
            page.loadError = page.friendlyError(e)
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
        var token = page.requestToken
        page.loadingMore = true
        page.loadMoreError = ""
        page.loadMoreSlow = false
        loadMoreSlowTimer.restart()
        ApiClient.comments(page.songId, page.comments.length, page.pageSize, 0, function(d) {
            if (token !== page.requestToken) return
            loadMoreSlowTimer.stop()
            page.loadingMore = false
            page.loadMoreSlow = false
            if (!d || d.code !== 200) {
                var msg = (d && (d.msg || d.message)) || ""
                page.loadMoreError = msg !== "" ? page.friendlyError(msg) : "加载更多失败，请稍后重试"
                return
            }
            page.loadMoreError = ""
            if (d.total !== undefined) {
                page.total = d.total
                page.commentCountChanged(page.total)
            }
            page.appendRaw(d.comments || [])
            page.rebuildView()
            if (d.more === false) page.noMore = true
        }, function(e) {
            if (token !== page.requestToken) return
            loadMoreSlowTimer.stop()
            page.loadingMore = false
            page.loadMoreSlow = false
            page.loadMoreError = page.friendlyError(e)
        })
    }

    Timer {
        id: slowTimer
        interval: 5000
        repeat: false
        onTriggered: if (page.loading && page.viewModel.length === 0) page.slow = true
    }
    Timer {
        id: loadMoreSlowTimer
        interval: 5000
        repeat: false
        onTriggered: if (page.loadingMore) page.loadMoreSlow = true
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

    // ── 顶栏（Bili 紧凑规格：28px）──
    Rectangle {
        id: backBtn
        x: 4; y: 2; width: 30; height: 24; radius: 12
        color: backMouse.pressed ? Theme.withAlpha(Theme.primary, 0.20) : Theme.bgSecondary
        border.width: 1
        border.color: backMouse.pressed ? Theme.primary : Theme.border
        scale: backMouse.pressed ? 0.93 : 1.0
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        AppIcon { anchors.centerIn: parent; size: 14; name: "chevron-left"; color: Theme.cText }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            anchors.margins: -4
            onClicked: page.backClicked()
        }
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 2; height: 24
        spacing: 5
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "评论"
            color: Theme.cBright
            font.pixelSize: Theme.fsHead
            font.weight: Font.Medium
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
        Text {
            visible: page.total > 0
            anchors.verticalCenter: parent.verticalCenter
            text: page.total > 0 ? page.fmtCount(page.total) : ""
            color: Theme.cOff
            font.pixelSize: Theme.fsCap
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
    }

    Rectangle {
        x: parent.width - width - 6; y: 2; width: 54; height: 24; radius: 12
        color: sortMouse.pressed ? Theme.withAlpha(Theme.primary, 0.20) : Theme.bgSecondary
        border.width: 1; border.color: sortMouse.pressed ? Theme.primary : Theme.border
        Row {
            anchors.centerIn: parent
            spacing: 3
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: page.sortMode === "hot" ? "最热" : "最新"
                color: Theme.cText
                font.pixelSize: Theme.fsSub
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 10; name: "chevron-down"; color: Theme.cOff }
        }
        MouseArea {
            id: sortMouse
            anchors.fill: parent
            anchors.margins: -4
            onClicked: page.toggleSort()
        }
    }
    Rectangle {
        x: 0; y: Theme.titleBarHeight - 1; width: parent.width; height: 1
        color: Theme.withAlpha(Theme.cBorder, 0.6)
    }

    // ── 首帧骨架 ──
    ListSkeleton {
        x: 8; y: Theme.titleBarHeight + 4
        width: page.width - 16
        height: page.height - y - 4
        variant: "comment"
        count: 2
        visible: page.loading && page.viewModel.length === 0 && !page.slow
    }

    // ── 评论列表（不开 reuseItems：每条含回复/展开态；用精简 cacheBuffer + 边距窗口）──
    ListView {
        id: list
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: Theme.titleBarHeight + 1
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2
        clip: true
        model: page.viewModel
        spacing: 0
        // 与 Bili 评论区保持一致：cacheBuffer 360 / 前 120 / 后 240。
        // 头像由 C++ 异步 ImageProvider 加载（不阻塞 UI 线程），滚动时无需再暂停加载。
        cacheBuffer: 360
        displayMarginBeginning: 120
        displayMarginEnd: 240
        boundsBehavior: Flickable.StopAtBounds

        onMovementEnded: {
            if (contentY + height >= contentHeight - 18) page.loadMore()
        }
        onFlickEnded: {
            if (contentY + height >= contentHeight - 18) page.loadMore()
        }

        delegate: Item {
            id: row
            width: list.width
            height: bodyCol.height + 20

            readonly property color avatarA: page.avatarColors(modelData.nickname)[0]
            readonly property color avatarB: page.avatarColors(modelData.nickname)[1]

            // 头像
            Item {
                x: 9; y: 10
                width: 28; height: 28
                CoverArt {
                    anchors.fill: parent
                    circular: true; radius: 14
                    visible: modelData.avatar !== ""
                    source: modelData.avatar !== "" ? modelData.avatar : ""
                    fallbackA: row.avatarA
                    fallbackB: row.avatarB
                }
                Rectangle {
                    anchors.fill: parent
                    visible: modelData.avatar === ""
                    radius: 14
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: row.avatarA }
                        GradientStop { position: 1.0; color: row.avatarB }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: String(modelData.nickname || "云").charAt(0)
                        color: "#FFFFFF"
                        font.pixelSize: Theme.fsSub
                        font.weight: Font.DemiBold
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                }
            }

            Column {
                id: bodyCol
                x: 45
                y: 10
                width: row.width - 45 - 12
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
                        color: Theme.cText
                        font.pixelSize: Theme.fsSub
                        font.weight: Font.Medium
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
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
                        width: hotRow.width + 8; height: 14; radius: 4
                        color: Theme.cRedTint
                        border.width: 1; border.color: Theme.cRedLine
                        Row {
                            id: hotRow
                            anchors.centerIn: parent
                            spacing: 2
                            AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 8; name: "flame"; color: Theme.cRedSoft }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "热评"
                                color: Theme.cRedSoft
                                font.pixelSize: Theme.fsMini
                                font.family: Theme.fontFamily
                                font.hintingPreference: Theme.textHinting
                                renderType: Theme.textRender
                            }
                        }
                    }
                }

                // 正文（最多 6 行，超出省略）
                Text {
                    width: parent.width
                    text: modelData.content
                    color: Theme.cText
                    font.pixelSize: Theme.fsBody
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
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
                    color: Theme.bgSecondary
                    border.width: 1; border.color: Theme.border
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
                        font.hintingPreference: Theme.textHinting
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
                        font.hintingPreference: Theme.textHinting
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
                                font.hintingPreference: Theme.textHinting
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
                x: 45
                width: row.width - 45 - 10
                height: 1
                anchors.bottom: parent.bottom
                color: Theme.cLine
            }
        }

        footer: Item {
            width: list.width
            height: page.viewModel.length > 0 ? 34 : 0
            visible: page.viewModel.length > 0
            Text {
                anchors.centerIn: parent
                width: parent.width - 24
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: {
                    if (page.loadMoreError !== "") return "加载失败，点击重试"
                    if (page.loadMoreSlow) return "网络较慢，正在加载…"
                    if (page.loadingMore) return "正在加载更多…"
                    if (page.noMore) return "— 没有更多评论了 —"
                    return "点击加载更多评论"
                }
                color: page.loadMoreError !== "" ? Theme.cRedSoft : (page.noMore ? Theme.cOff : Theme.cSub)
                font.pixelSize: Theme.fsCap
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            MouseArea {
                anchors.fill: parent
                enabled: page.viewModel.length > 0
                         && (page.loadMoreError !== ""
                             || (!page.loadingMore && !page.noMore && !page.loading))
                onClicked: page.loadMore()
            }
        }
    }

    // 空态 / 弱网 / 错误占位（B 站风格：圆形图标 + 标题 + 说明 + 重新加载按钮）
    Column {
        id: emptyState
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: 10
        width: Math.min(page.width - 40, 240)
        spacing: 5

        readonly property bool isError: page.loadError !== ""
        readonly property bool isSlow: page.slow && !isError
        readonly property bool showRetry: isSlow || isError
        readonly property string stateIcon: isSlow ? "wifi-off"
            : isError ? page.errorIcon(page.loadError)
            : "inbox"
        readonly property string stateTitle: isSlow ? "网络较慢，仍在加载"
            : isError ? (page.errorIcon(page.loadError) === "wifi-off" ? "网络不给力" : "评论加载失败")
            : "还没有评论"
        readonly property string stateDetail: isSlow ? "可继续等待，或点击重新加载"
            : isError ? (page.errorIcon(page.loadError) === "wifi-off"
                        ? "请检查 WiFi 或网络连接后重试" : page.loadError)
            : "这首歌暂时没有评论"
        visible: isSlow || (!page.loading && (isError || page.viewModel.length === 0))

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 32; height: 32; radius: 16
            color: Theme.bgSecondary
            border.width: 1
            border.color: emptyState.isError ? Theme.cRedLine : Theme.cBorder
            AppIcon {
                anchors.centerIn: parent
                size: 16
                name: emptyState.stateIcon
                color: emptyState.isError ? Theme.cRedSoft : Theme.cSub
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: emptyState.stateTitle
            color: Theme.cBright
            font.pixelSize: Theme.fsBody
            font.weight: Font.Medium
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
            elide: Text.ElideRight
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            visible: text.length > 0
            horizontalAlignment: Text.AlignHCenter
            text: emptyState.stateDetail
            color: Theme.cOff
            font.pixelSize: Theme.fsCap
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        Item { width: 1; height: 1 }

        // “重新加载”胶囊按钮（带图标与按压反馈）
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: emptyState.showRetry
            width: retryRow.width + 26
            height: 26
            radius: 13
            color: retryMouse.pressed ? Theme.withAlpha(Theme.primary, 0.22) : Theme.cSurface
            border.width: 1
            border.color: retryMouse.pressed ? Theme.primary : Theme.cBorderHi
            scale: retryMouse.pressed ? 0.94 : 1.0
            Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: Theme.animFast } }
            Row {
                id: retryRow
                anchors.centerIn: parent
                spacing: 4
                AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 11
                    name: "refresh-cw"
                    color: Theme.cRedSoft
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "重新加载"
                    color: Theme.cRedSoft
                    font.pixelSize: Theme.fsSub
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }
            MouseArea {
                id: retryMouse
                anchors.fill: parent
                anchors.margins: -4
                onClicked: page.reload()
            }
        }
    }
}
