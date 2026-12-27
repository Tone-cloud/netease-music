import QtQuick 2.12
import "../components"

Rectangle {
    id: searchPage
    objectName: "search"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.bgPrimary
    clip: true

    signal backClicked()
    signal playSong(var song, var contextSongs)

    property var searchResults: []
    property string searchText: ""
    property bool searching: false
    property var searchHistory: []
    property var hotKeywords: ["周杰伦", "晴天", "薛之谦", "林俊杰", "陈奕迅", "告五人"]

    Component.onCompleted: {
        ApiClient.getSearchHistory(function(d) {
            if (d && d.code === 200 && d.history) {
                searchPage.searchHistory = d.history
            }
        }, null)
    }

    VirtualKeyboardInput {
        id: searchKeyboard
        onAccepted: function(content) {
            var kw = String(content || "").trim()
            if (kw.length > 0) {
                searchInput.text = kw
                doSearch()
            }
        }
    }

    // ── 顶部搜索栏 ──
    Rectangle {
        id: searchBar
        width: parent.width
        height: 36
        color: Theme.bgPrimary

        Item {
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 8

            // 返回
            Rectangle {
                id: backBtn
                width: 26
                height: 26
                radius: 13
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                color: backMouse.pressed ? Theme.withAlpha(Theme.primary, 0.35) : Theme.bgCard

                Text {
                    anchors.centerIn: parent
                    text: "‹"
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontLarge
                    font.bold: true
                    font.family: Theme.fontFamily
                    y: -1
                }
                MouseArea {
                    id: backMouse
                    anchors.fill: parent
                    anchors.margins: -3
                    onClicked: searchPage.backClicked()
                }
            }

            // 搜索输入胶囊
            Rectangle {
                id: inputPill
                anchors.left: backBtn.right
                anchors.leftMargin: 6
                anchors.right: searchBtn.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                height: 28
                radius: 14
                color: inputMouse.pressed ? Theme.bgCardHover : Theme.bgInput
                border.color: inputMouse.pressed ? Theme.primary : Theme.border
                border.width: 1

                Text {
                    id: searchGlyph
                    anchors.left: parent.left
                    anchors.leftMargin: 9
                    anchors.verticalCenter: parent.verticalCenter
                    text: "⌕"
                    color: searchInput.text.length > 0 ? Theme.primaryLight : Theme.textTertiary
                    font.pixelSize: Theme.fontMedium
                    font.family: Theme.fontFamily
                }

                Text {
                    id: displayText
                    anchors.left: searchGlyph.right
                    anchors.leftMargin: 5
                    anchors.right: clearBtn.left
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    text: searchInput.text.length > 0 ? searchInput.text : "搜索歌曲、歌手"
                    color: searchInput.text.length > 0 ? Theme.textPrimary : Theme.textTertiary
                    font.pixelSize: Theme.fontSmall
                    font.family: Theme.fontFamily
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }

                Rectangle {
                    id: clearBtn
                    visible: searchInput.text.length > 0
                    anchors.right: parent.right
                    anchors.rightMargin: 7
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16
                    height: 16
                    radius: 8
                    color: clearMouse.pressed ? Theme.withAlpha(Theme.primary, 0.6) : Theme.bgCardHover

                    Text {
                        anchors.centerIn: parent
                        text: "×"
                        color: Theme.textSecondary
                        font.pixelSize: Theme.fontTiny
                        font.bold: true
                        font.family: Theme.fontFamily
                    }
                    MouseArea {
                        id: clearMouse
                        anchors.fill: parent
                        anchors.margins: -4
                        onClicked: {
                            searchInput.text = ""
                            searchPage.searchResults = []
                        }
                    }
                }

                TextInput {
                    id: searchInput
                    visible: false
                }

                MouseArea {
                    id: inputMouse
                    anchors.fill: parent
                    onClicked: searchKeyboard.open(searchInput.text)
                }
            }

            // 搜索按钮
            Rectangle {
                id: searchBtn
                width: 46
                height: 28
                radius: 14
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                color: searchMouse.pressed ? Theme.primaryDark : Theme.primary
                scale: searchMouse.pressed ? 0.94 : 1.0
                Behavior on scale { NumberAnimation { duration: 80 } }

                Text {
                    anchors.centerIn: parent
                    text: "搜索"
                    color: "white"
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                    font.family: Theme.fontFamily
                }
                MouseArea {
                    id: searchMouse
                    anchors.fill: parent
                    anchors.margins: -2
                    onClicked: if (searchInput.text.trim().length > 0) doSearch()
                }
            }
        }
    }

    // ── 发现 / 历史（未搜索时）──
    Flickable {
        id: discoverFlick
        anchors.top: searchBar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentWidth: width
        contentHeight: discoverCol.height
        clip: true
        visible: !searchPage.searching && searchPage.searchResults.length === 0
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: discoverCol
            width: parent.width
            spacing: 8

            // 热门搜索
            Column {
                width: parent.width
                spacing: 6

                Row {
                    x: 10
                    spacing: 6
                    Rectangle {
                        width: 3
                        height: 11
                        radius: 2
                        color: Theme.primary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: "热门搜索"
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontSmall
                        font.bold: true
                        font.family: Theme.fontFamily
                    }
                    Text {
                        text: "点击快速搜索"
                        color: Theme.textTertiary
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Flow {
                    x: 10
                    width: parent.width - 20
                    spacing: 6

                    Repeater {
                        model: searchPage.hotKeywords
                        Rectangle {
                            width: hotText.width + 18
                            height: 26
                            radius: 13
                            color: hotMouse.pressed ? Theme.withAlpha(Theme.primary, 0.35) : Theme.bgCard
                            border.color: Theme.border
                            border.width: 1

                            Text {
                                id: hotText
                                anchors.centerIn: parent
                                text: index < 3 ? "# " + modelData : modelData
                                color: index < 3 ? Theme.primaryLight : Theme.textSecondary
                                font.pixelSize: Theme.fontTiny
                                font.family: Theme.fontFamily
                            }
                            MouseArea {
                                id: hotMouse
                                anchors.fill: parent
                                onClicked: {
                                    searchInput.text = modelData
                                    doSearch()
                                }
                            }
                        }
                    }
                }
            }

            // 搜索历史
            Column {
                width: parent.width
                spacing: 6
                visible: searchPage.searchHistory.length > 0

                Row {
                    x: 10
                    width: parent.width - 20
                    spacing: 6

                    Rectangle {
                        width: 3
                        height: 11
                        radius: 2
                        color: Theme.primary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: "搜索历史"
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontSmall
                        font.bold: true
                        font.family: Theme.fontFamily
                    }
                    Item { width: 1; height: 1 }
                    Text {
                        text: "清空"
                        color: Theme.primaryLight
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        anchors.verticalCenter: parent.verticalCenter
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -5
                            onClicked: {
                                ApiClient.clearSearchHistory(function(d) {
                                    if (d && d.code === 200) searchPage.searchHistory = []
                                })
                            }
                        }
                    }
                }

                Flow {
                    x: 10
                    width: parent.width - 20
                    spacing: 6

                    Repeater {
                        model: searchPage.searchHistory
                        Rectangle {
                            width: historyText.width + 18
                            height: 26
                            radius: 13
                            color: histMouse.pressed ? Theme.bgCardHover : Theme.bgSecondary
                            border.color: Theme.borderLight
                            border.width: 1

                            Text {
                                id: historyText
                                anchors.centerIn: parent
                                text: modelData
                                color: Theme.textSecondary
                                font.pixelSize: Theme.fontTiny
                                font.family: Theme.fontFamily
                                maximumLineCount: 1
                            }
                            MouseArea {
                                id: histMouse
                                anchors.fill: parent
                                onClicked: {
                                    searchInput.text = modelData
                                    doSearch()
                                }
                            }
                        }
                    }
                }
            }

            // 空状态提示
            Item {
                width: parent.width
                height: 50
                visible: searchPage.searchHistory.length === 0
                Text {
                    anchors.centerIn: parent
                    text: "输入歌名、歌手，发现你想听的音乐"
                    color: Theme.textTertiary
                    font.pixelSize: Theme.fontTiny
                    font.family: Theme.fontFamily
                }
            }
        }
    }

    // 搜索中
    Text {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 8
        text: "正在搜索..."
        color: Theme.textTertiary
        font.pixelSize: Theme.fontSmall
        font.family: Theme.fontFamily
        visible: searchPage.searching
    }

    // ── 搜索结果列表 ──
    ListView {
        id: resultList
        anchors.top: searchBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: 2
        clip: true
        visible: searchPage.searchResults.length > 0
        model: searchPage.searchResults
        cacheBuffer: 240
        spacing: 4

        header: Item { width: 1; height: 2 }

        delegate: Rectangle {
            x: 8
            width: resultList.width - 16
            height: 42
            radius: 10
            color: itemMouse.pressed ? Theme.bgCardHover : Theme.bgCard
            border.color: Theme.border
            border.width: 1

            Row {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 8

                // 封面
                Rectangle {
                    width: 30
                    height: 30
                    radius: 7
                    clip: true
                    color: Theme.bgTertiary
                    anchors.verticalCenter: parent.verticalCenter

                    Image {
                        anchors.fill: parent
                        source: modelData.cover || ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        sourceSize.width: 60
                        sourceSize.height: 60
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: !modelData.cover
                        text: index + 1
                        color: index < 3 ? Theme.primaryLight : Theme.textTertiary
                        font.pixelSize: Theme.fontTiny
                        font.bold: true
                        font.family: Theme.fontFamily
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 30 - 8 - 28 - 8
                    spacing: 1

                    Text {
                        text: modelData.name || ""
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontSmall
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                        width: parent.width
                        maximumLineCount: 1
                    }
                    Text {
                        text: (modelData.artist || "未知歌手") + (modelData.album ? " · " + modelData.album : "")
                        color: Theme.textTertiary
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                        width: parent.width
                        maximumLineCount: 1
                    }
                }

                Rectangle {
                    width: 26
                    height: 26
                    radius: 13
                    anchors.verticalCenter: parent.verticalCenter
                    color: playMouse.pressed ? Theme.primaryDark : Theme.withAlpha(Theme.primary, 0.9)

                    Text {
                        anchors.centerIn: parent
                        text: "▶"
                        color: "white"
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                    }
                    MouseArea {
                        id: playMouse
                        anchors.fill: parent
                        anchors.margins: -3
                        onClicked: searchPage.playSong(modelData, searchPage.searchResults)
                    }
                }
            }

            MouseArea {
                id: itemMouse
                z: -1
                anchors.fill: parent
                onClicked: searchPage.playSong(modelData, searchPage.searchResults)
            }
        }

        footer: Item { width: 1; height: 8 }
    }

    function addHistory(kw) {
        if (!kw) return
        ApiClient.addSearchHistory(kw, function(d) {
            if (d && d.code === 200 && d.history) searchPage.searchHistory = d.history
        }, null)
    }

    function doSearch() {
        var kw = searchInput.text.trim()
        if (!kw) return
        searchPage.searchText = kw
        addHistory(kw)
        searchPage.searching = true
        searchPage.searchResults = []
        ApiClient.search(kw, function(d) {
            searchPage.searching = false
            if (d && d.code === 200 && d.result && d.result.songs) {
                var list = []
                for (var i = 0; i < Math.min(d.result.songs.length, 30); i++) {
                    var s = d.result.songs[i]
                    var artists = []
                    if (s.ar) for (var j = 0; j < s.ar.length; j++) artists.push(s.ar[j].name)
                    if (s.artists) for (var k = 0; k < s.artists.length; k++) artists.push(s.artists[k].name)
                    list.push({
                        id: s.id,
                        name: s.name,
                        artist: artists.join(" / "),
                        album: s.al ? s.al.name : (s.album ? s.album.name : ""),
                        cover: s.al ? (s.al.picUrl || "") : (s.album ? (s.album.picUrl || "") : ""),
                        duration: s.dt || s.duration || 0
                    })
                }
                searchPage.searchResults = list
            }
        }, function(e) {
            searchPage.searching = false
            console.log("[search] 搜索失败:", e)
        })
    }
}
