import QtQuick 2.12
import NeteasePlayer 1.0
import "../components"

/**
 * 播放页（网易云风格）：
 * 旋转黑胶封面 + 歌曲信息/歌词 + 进度条 + 插件队列控制（上一首/播放暂停/下一首/下载/队列）
 * 播放队列完全由插件维护，宿主系统播放器只负责解码播放。
 */
Rectangle {
    id: playerPage
    objectName: "player"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.bgPrimary
    clip: true

    signal backClicked()
    signal prevClicked()
    signal nextClicked()
    signal playPauseClicked()
    signal replayClicked()
    signal downloadRequested(var song, bool withLyrics)
    signal queueIndexClicked(int index)

    property NeteasePlayer player: null
    property var currentSong: null
    property var playlist: []
    property int currentIndex: -1
    property string playState: "idle"       // idle | loading | playing | paused | error
    property string statusMessage: ""
    property real positionMs: 0
    property real durationMs: 0
    property string currentLyric: ""
    property string nextLyric: ""
    property bool hasLyrics: false
    property bool queueVisible: false
    property var pathResolver: null

    function songHasLocal(song) {
        if (!song) return false
        if (playerPage.pathResolver) {
            var p = playerPage.pathResolver(song)
            return p !== undefined && p !== null && p !== ""
        }
        return (song.localPath !== undefined && song.localPath !== null && song.localPath !== "")
                || song.downloaded === true
    }

    function fmtTime(ms) {
        if (!ms || ms < 0) return "00:00"
        var total = Math.floor(ms / 1000)
        var m = Math.floor(total / 60)
        var s = total % 60
        return (m < 10 ? "0" + m : "" + m) + ":" + (s < 10 ? "0" + s : "" + s)
    }

    // 背景红色柔光
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 150
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#38C62F2F" }
            GradientStop { position: 0.5; color: "#16C62F2F" }
            GradientStop { position: 1.0; color: "#000C0D12" }
        }
    }

    TopBar {
        id: topBar
        title: "正在播放"
        subtitle: playerPage.playlist.length > 0
                  ? ("插件队列 · " + (playerPage.currentIndex + 1) + " / " + playerPage.playlist.length)
                  : "暂无播放队列"
        actionText: "队列"
        actionVisible: playerPage.playlist.length > 0
        onBackClicked: playerPage.backClicked()
        onActionClicked: playerPage.queueVisible = true
    }

    // ── 旋转唱片 ──
    Item {
        id: discBox
        x: 14
        y: 40
        width: 78
        height: 78

        // 播放中发光环
        Rectangle {
            anchors.centerIn: parent
            width: 82
            height: 82
            radius: 41
            color: "transparent"
            border.color: Theme.withAlpha(Theme.primaryLight, 0.55)
            border.width: 2
            visible: playerPage.playState === "playing"
        }

        Rectangle {
            id: discPlate
            anchors.centerIn: parent
            width: 74
            height: 74
            radius: 37
            color: "#141419"
            border.color: "#2E2E3A"
            border.width: 1

            // 唱片纹路
            Rectangle { anchors.centerIn: parent; width: 64; height: 64; radius: 32; color: "transparent"; border.color: "#25252F"; border.width: 1 }
            Rectangle { anchors.centerIn: parent; width: 56; height: 56; radius: 28; color: "transparent"; border.color: "#22222C"; border.width: 1 }
            Rectangle { anchors.centerIn: parent; width: 48; height: 48; radius: 24; color: "transparent"; border.color: "#2A2A36"; border.width: 1 }

            // 封面
            Rectangle {
                anchors.centerIn: parent
                width: 44
                height: 44
                radius: 9
                clip: true
                color: Theme.bgTertiary

                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.withAlpha(Theme.primary, 0.8) }
                    GradientStop { position: 1.0; color: Theme.gradientDeep }
                }

                Image {
                    anchors.fill: parent
                    source: playerPage.currentSong && playerPage.currentSong.cover ? playerPage.currentSong.cover : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    visible: playerPage.currentSong != null && !!playerPage.currentSong.cover
                }

                Text {
                    anchors.centerIn: parent
                    text: "♪"
                    color: "#CCFFFFFF"
                    font.pixelSize: Theme.fontLarge
                    font.family: Theme.fontFamily
                    visible: !playerPage.currentSong || !playerPage.currentSong.cover
                }
            }

            // 中心轴
            Rectangle {
                anchors.centerIn: parent
                width: 7
                height: 7
                radius: 3.5
                color: "#F2F3F7"
                border.color: Theme.primary
                border.width: 1
                z: 2
            }

            RotationAnimation on rotation {
                running: playerPage.playState === "playing"
                loops: Animation.Infinite
                from: 0
                to: 360
                duration: 14000
                easing.type: Easing.Linear
            }
        }
    }

    onCurrentSongChanged: if (discPlate) discPlate.rotation = 0

    // ── 歌曲信息 + 歌词 ──
    Item {
        x: 108
        y: 30
        width: 202
        height: 88

        Text {
            id: titleText
            width: parent.width
            text: playerPage.currentSong ? (playerPage.currentSong.name || "未知歌曲") : "还未开始播放"
            color: Theme.textPrimary
            font.pixelSize: Theme.fontBody
            font.bold: true
            font.family: Theme.fontFamily
            elide: Text.ElideRight
            maximumLineCount: 1
        }

        Text {
            id: artistText
            anchors.top: titleText.bottom
            anchors.topMargin: 1
            width: parent.width
            text: playerPage.currentSong
                  ? ((playerPage.currentSong.artist || "未知歌手")
                     + (playerPage.currentSong.album ? " · " + playerPage.currentSong.album : ""))
                  : "从歌单或搜索中选择歌曲"
            color: Theme.textSecondary
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
            elide: Text.ElideRight
            maximumLineCount: 1
        }

        // 歌词/状态卡片
        Rectangle {
            anchors.top: artistText.bottom
            anchors.topMargin: 6
            width: parent.width
            height: 48
            radius: 10
            color: Theme.withAlpha(Theme.bgCard, 0.72)
            border.color: Theme.border
            border.width: 1
            clip: true

            // 当前歌词
            Text {
                id: lyricMain
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.top: parent.top
                anchors.topMargin: 6
                text: {
                    if (playerPage.playState === "error" && playerPage.statusMessage !== "")
                        return playerPage.statusMessage
                    if (playerPage.hasLyrics)
                        return playerPage.currentLyric
                    if (playerPage.playState === "loading" || playerPage.playState === "playing" || playerPage.playState === "paused")
                        return playerPage.statusMessage !== "" ? playerPage.statusMessage : "正在播放"
                    return playerPage.currentSong ? (playerPage.currentSong.downloaded ? "已下载，点击播放" : "未下载，点击下载按钮") : "选择一首歌开始播放"
                }
                color: playerPage.playState === "error" ? Theme.error
                       : (playerPage.hasLyrics ? Theme.primaryLight : Theme.textSecondary)
                font.pixelSize: Theme.fontSmall
                font.bold: playerPage.hasLyrics || playerPage.playState === "error"
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            // 下一句歌词
            Text {
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.top: lyricMain.bottom
                anchors.topMargin: 3
                visible: playerPage.hasLyrics && playerPage.nextLyric !== ""
                text: playerPage.nextLyric
                color: Theme.textTertiary
                font.pixelSize: Theme.fontTiny
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            // 状态提示行（无歌词时显示播放状态）
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 5
                spacing: 5
                visible: !playerPage.hasLyrics

                Rectangle {
                    width: 6
                    height: 6
                    radius: 3
                    anchors.verticalCenter: parent.verticalCenter
                    color: playerPage.playState === "playing" ? Theme.success
                           : (playerPage.playState === "paused" ? Theme.warning
                              : (playerPage.playState === "error" ? Theme.error : Theme.primary))
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: playerPage.playState === "loading" ? "正在加载..."
                          : (playerPage.playState === "playing" ? "正在播放"
                             : (playerPage.playState === "paused" ? "已暂停"
                                : (playerPage.playState === "error" ? "播放出错" : "等待播放")))
                    color: Theme.textTertiary
                    font.pixelSize: Theme.fontTiny
                    font.family: Theme.fontFamily
                }
            }
        }
    }

    // ── 进度条 ──
    Item {
        id: progressRow
        x: 16
        y: 119
        width: parent.width - 32
        height: 14

        Text {
            id: curTimeText
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 30
            text: fmtTime(playerPage.positionMs)
            color: Theme.textTertiary
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
        }

        Rectangle {
            id: progressTrack
            anchors.left: curTimeText.right
            anchors.leftMargin: 4
            anchors.right: durTimeText.left
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            height: 3
            radius: 2
            color: Theme.border

            Rectangle {
                width: parent.width * (playerPage.durationMs > 0
                                       ? Math.max(0, Math.min(1, playerPage.positionMs / playerPage.durationMs)) : 0)
                height: parent.height
                radius: 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Theme.primary }
                    GradientStop { position: 1.0; color: Theme.primaryLight }
                }
            }
            Rectangle {
                visible: playerPage.durationMs > 0
                width: 7
                height: 7
                radius: 4
                color: "white"
                border.color: Theme.primary
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter
                x: parent.width * (playerPage.durationMs > 0
                                   ? Math.max(0, Math.min(1, playerPage.positionMs / playerPage.durationMs)) : 0) - 3
            }
        }

        Text {
            id: durTimeText
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 30
            horizontalAlignment: Text.AlignRight
            text: fmtTime(playerPage.durationMs)
            color: Theme.textTertiary
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
        }
    }

    // ── 底部控制按钮 ──
    Item {
        id: controls
        x: 0
        y: 133
        width: parent.width
        height: 36

        // 上一首
        Rectangle {
            id: prevBtn
            x: 64
            anchors.verticalCenter: parent.verticalCenter
            width: 28
            height: 28
            radius: 14
            color: prevMouse.pressed ? Theme.bgCardHover : Theme.bgCard
            border.color: Theme.borderLight
            border.width: 1

            Text {
                anchors.centerIn: parent
                text: "|<"
                color: Theme.textPrimary
                font.pixelSize: Theme.fontSmall
                font.bold: true
                font.family: Theme.fontFamily
            }
            MouseArea {
                id: prevMouse
                anchors.fill: parent
                anchors.margins: -4
                onClicked: playerPage.prevClicked()
            }
        }

        // 播放 / 暂停（主按钮）
        Rectangle {
            id: playBtn
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            width: 36
            height: 36
            radius: 18
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.primaryLight }
                GradientStop { position: 1.0; color: Theme.primary }
            }
            border.color: "#33FFFFFF"
            border.width: 1
            scale: playMouse.pressed ? 0.92 : 1.0
            Behavior on scale { NumberAnimation { duration: 80 } }

            Text {
                anchors.centerIn: parent
                text: playerPage.playState === "playing" ? "||" : "▶"
                color: "white"
                font.pixelSize: playerPage.playState === "playing" ? Theme.fontSmall : Theme.fontMedium
                font.bold: true
                font.family: Theme.fontFamily
            }
            MouseArea {
                id: playMouse
                anchors.fill: parent
                anchors.margins: -4
                onClicked: playerPage.playPauseClicked()
            }
        }

        // 下一首
        Rectangle {
            id: nextBtn
            x: 216
            anchors.verticalCenter: parent.verticalCenter
            width: 28
            height: 28
            radius: 14
            color: nextMouse.pressed ? Theme.bgCardHover : Theme.bgCard
            border.color: Theme.borderLight
            border.width: 1

            Text {
                anchors.centerIn: parent
                text: ">|"
                color: Theme.textPrimary
                font.pixelSize: Theme.fontSmall
                font.bold: true
                font.family: Theme.fontFamily
            }
            MouseArea {
                id: nextMouse
                anchors.fill: parent
                anchors.margins: -4
                onClicked: playerPage.nextClicked()
            }
        }

        // 下载 / 已下载
        Rectangle {
            id: downloadBtn
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 58
            height: 26
            radius: 13
            color: downloadMouse.pressed ? Theme.bgCardHover : Theme.bgCard
            border.color: playerPage.currentSong && playerPage.currentSong.downloaded === true
                         ? Theme.withAlpha(Theme.success, 0.7) : Theme.primary
            border.width: 1

            Text {
                anchors.centerIn: parent
                text: playerPage.currentSong && playerPage.currentSong.downloaded === true ? "已下载" : "↓ 下载"
                color: playerPage.currentSong && playerPage.currentSong.downloaded === true
                       ? Theme.success : Theme.primaryLight
                font.pixelSize: Theme.fontTiny
                font.bold: true
                font.family: Theme.fontFamily
            }
            MouseArea {
                id: downloadMouse
                anchors.fill: parent
                anchors.margins: -3
                onClicked: if (playerPage.currentSong) playerPage.downloadRequested(playerPage.currentSong, true)
            }
        }
    }

    // ── 播放队列弹层 ──
    Rectangle {
        id: queuePanel
        visible: playerPage.queueVisible
        anchors.fill: parent
        color: Theme.bgOverlay
        z: 60

        MouseArea {
            anchors.fill: parent
            onClicked: playerPage.queueVisible = false
        }

        Rectangle {
            width: 256
            height: 132
            radius: 16
            color: Theme.bgSecondary
            border.color: Theme.borderLight
            border.width: 1
            anchors.centerIn: parent

            Item {
                id: queueHeader
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 30
                Rectangle {
                    width: 3
                    height: 12
                    radius: 2
                    color: Theme.primary
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    text: "播放队列（" + playerPage.playlist.length + " 首）"
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                    font.family: Theme.fontFamily
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: 22
                    height: 22
                    radius: 11
                    color: closeQueueMouse.pressed ? Theme.bgCardHover : Theme.bgCard
                    Text {
                        anchors.centerIn: parent
                        text: "×"
                        color: Theme.textSecondary
                        font.pixelSize: Theme.fontBody
                        font.family: Theme.fontFamily
                    }
                    MouseArea {
                        id: closeQueueMouse
                        anchors.fill: parent
                        anchors.margins: -3
                        onClicked: playerPage.queueVisible = false
                    }
                }
            }

            ListView {
                anchors.top: queueHeader.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 8
                clip: true
                model: playerPage.playlist
                spacing: 4
                currentIndex: playerPage.currentIndex
                delegate: Rectangle {
                    width: parent.width
                    height: 34
                    radius: 9
                    color: index === playerPage.currentIndex ? Theme.redSoft
                           : (queueItemMouse.pressed ? Theme.bgCardHover : Theme.bgCard)
                    border.color: index === playerPage.currentIndex ? Theme.primary : Theme.border
                    border.width: 1

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 9
                        anchors.rightMargin: 9
                        spacing: 6
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 18
                            text: index === playerPage.currentIndex ? "▶" : (index + 1)
                            color: index === playerPage.currentIndex ? Theme.primaryLight : Theme.textTertiary
                            font.pixelSize: Theme.fontTiny
                            font.family: Theme.fontFamily
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 24 - 16
                            spacing: 0
                            Text {
                                width: parent.width
                                text: modelData.name || "未知歌曲"
                                color: index === playerPage.currentIndex ? "white" : Theme.textPrimary
                                font.pixelSize: Theme.fontTiny
                                font.bold: index === playerPage.currentIndex
                                font.family: Theme.fontFamily
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }
                            Text {
                                width: parent.width
                                text: (modelData.artist || "未知歌手") + (playerPage.songHasLocal(modelData) ? "" : " · 未下载")
                                color: Theme.textTertiary
                                font.pixelSize: Theme.fontTiny
                                font.family: Theme.fontFamily
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }
                        }
                    }
                    MouseArea {
                        id: queueItemMouse
                        anchors.fill: parent
                        onClicked: {
                            playerPage.queueVisible = false
                            playerPage.queueIndexClicked(index)
                        }
                    }
                }
            }
        }
    }
}
