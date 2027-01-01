import QtQuick 2.12
import "../components"

Rectangle {
    id: toplistPage
    objectName: "toplist"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.bgPrimary
    clip: true

    signal backClicked()
    signal openPlaylist(var id, int index)
    signal loaded(var item)

    property var toplists: []
    property bool loading: true

    Component.onCompleted: {
        ApiClient.toplist(function(d) {
            var list = []
            if (d && d.code === 200 && d.list) {
                for (var i = 0; i < d.list.length; i++) {
                    var item = d.list[i]
                    list.push({ name: item.name, id: item.id, desc: item.updateFrequency || "网易云音乐官方榜单" })
                }
            }
            toplistPage.toplists = list
            toplistPage.loading = false
            toplistPage.loaded(toplistPage)
        }, function() {
            toplistPage.loading = false
            toplistPage.loaded(toplistPage)
        })
    }

    TopBar {
        id: topBar
        title: "排行榜"
        subtitle: toplistPage.loading ? "加载中..." : "网易云音乐官方榜单"
        onBackClicked: toplistPage.backClicked()
    }

    Column {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 10
        spacing: 8
        visible: toplistPage.toplists.length === 0

        Rectangle {
            width: 40
            height: 40
            radius: 20
            color: Theme.bgCard
            anchors.horizontalCenter: parent.horizontalCenter
            Text {
                anchors.centerIn: parent
                text: toplistPage.loading ? "…" : "♛"
                color: Theme.textTertiary
                font.pixelSize: Theme.fontLarge
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: toplistPage.loading ? "正在加载榜单..." : "暂无榜单数据"
            color: Theme.textTertiary
            font.pixelSize: Theme.fontSmall
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }
    }

    ListView {
        id: toplistList
        anchors.top: topBar.bottom
        anchors.topMargin: 6
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        clip: true
        cacheBuffer: 240
        visible: toplistPage.toplists.length > 0
        model: toplistPage.toplists
        spacing: 5

        header: Item { width: 1; height: 2 }
        footer: Item { width: 1; height: 8 }

        delegate: Rectangle {
            x: 8
            width: toplistList.width - 16
            height: 40
            radius: 10
            color: itemMouse.pressed ? Theme.bgCardHover : Theme.bgCard
            border.color: Theme.border
            border.width: 1

            scale: itemMouse.pressed ? 0.98 : 1.0
            Behavior on scale { NumberAnimation { duration: 70 } }

            Row {
                anchors.fill: parent
                anchors.leftMargin: 9
                anchors.rightMargin: 9
                spacing: 8

                // 排名徽标
                Rectangle {
                    width: 26
                    height: 26
                    radius: 8
                    anchors.verticalCenter: parent.verticalCenter
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: index < 3 ? Theme.primaryLight : Theme.bgTertiary }
                        GradientStop { position: 1.0; color: index < 3 ? Theme.primaryDark : Theme.bgCardHover }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: index + 1
                        color: index < 3 ? "white" : Theme.textSecondary
                        font.pixelSize: Theme.fontSmall
                        font.bold: true
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 26 - 8 - 16
                    spacing: 1

                    Text {
                        text: modelData.name
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontSmall
                        font.bold: true
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                        elide: Text.ElideRight
                        width: parent.width
                        maximumLineCount: 1
                    }
                    Text {
                        text: modelData.desc
                        color: Theme.textTertiary
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                        elide: Text.ElideRight
                        width: parent.width
                        maximumLineCount: 1
                    }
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
                id: itemMouse
                anchors.fill: parent
                onClicked: toplistPage.openPlaylist(modelData.id, index)
            }
        }
    }
}
