import QtQuick 2.12
import "."

// 全局播放队列弹层：点击背景或 × 关闭
Rectangle {
    id: panel
    anchors.fill: parent
    color: Theme.bgOverlay
    visible: false
    z: 90

    property var playlist: []
    property int currentIndex: -1

    signal closeClicked()
    signal indexClicked(int index)
    signal downloadClicked(var song)

    function open() { visible = true }

    MouseArea {
        anchors.fill: parent
        onClicked: panel.closeClicked()
    }

    Rectangle {
        width: 284
        height: 140
        radius: 14
        anchors.centerIn: parent
        color: Theme.cSurface
        border.color: Theme.cBorder
        border.width: 1

        MouseArea { anchors.fill: parent }

        Item {
            id: header
            width: parent.width
            height: 28

            Rectangle { x: 12; y: 8; width: 2; height: 11; radius: 1; color: Theme.cRed }
            Text {
                x: 19; y: 0; height: 28
                verticalAlignment: Text.AlignVCenter
                text: "播放队列"
                color: Theme.cBright
                font.pixelSize: 10
                font.weight: Font.Medium
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
            Text {
                x: 66; y: 0; height: 28
                verticalAlignment: Text.AlignVCenter
                text: panel.playlist.length + " 首"
                color: Theme.cOff
                font.pixelSize: 8
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: 22; height: 22; radius: 11
                color: closeMouse.pressed ? Theme.cSurface2 : Theme.cSurface
                border.color: Theme.cBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: "×"
                    color: Theme.cSub
                    font.pixelSize: 14
                    font.family: Theme.fontFamily
                    renderType: Theme.textRender
                }
                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    onClicked: panel.closeClicked()
                }
            }
        }

        ListView {
            id: list
            anchors.top: header.bottom
            anchors.topMargin: 2
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            anchors.bottomMargin: 6
            clip: true
            model: panel.playlist
            spacing: 3
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
                width: list.width
                height: 28
                radius: 7
                color: index === panel.currentIndex
                       ? Theme.cRedTint
                       : (rowMouse.pressed ? Theme.cSurface2 : "transparent")
                border.width: index === panel.currentIndex ? 1 : 0
                border.color: Theme.cRedLine

                Rectangle {
                    x: 8; width: 2; height: 8; radius: 1; y: 10
                    color: Theme.cRed
                    visible: index === panel.currentIndex
                }
                Rectangle {
                    x: 11; width: 2; height: 12; radius: 1; y: 8
                    color: Theme.cRed
                    visible: index === panel.currentIndex
                }
                Rectangle {
                    x: 14; width: 2; height: 6; radius: 1; y: 11
                    color: Theme.cRed
                    visible: index === panel.currentIndex
                }
                Text {
                    x: index === panel.currentIndex ? 22 : 8
                    y: 0; width: 190; height: 28
                    verticalAlignment: Text.AlignVCenter
                    text: (index + 1) + ". " + (modelData.name || "未知歌曲")
                    color: index === panel.currentIndex ? Theme.cRedSoft : Theme.cBright
                    font.pixelSize: 9
                    font.family: Theme.fontFamily
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
                Text {
                    x: 226; y: 0; width: 34; height: 28
                    verticalAlignment: Text.AlignVCenter
                    horizontalAlignment: Text.AlignRight
                    text: modelData.downloaded === true ? "" : "未下载"
                    color: Theme.cOff
                    font.pixelSize: 7
                    font.family: Theme.fontFamily
                    renderType: Theme.textRender
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    visible: modelData.downloaded !== true
                    text: "↓"
                    color: Theme.cRedSoft
                    font.pixelSize: 12
                    font.family: Theme.fontFamily
                    renderType: Theme.textRender
                    MouseArea {
                        anchors.centerIn: parent
                        width: 26; height: 28
                        onClicked: panel.downloadClicked(modelData)
                    }
                }
                MouseArea {
                    id: rowMouse
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.rightMargin: 30
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    onClicked: panel.indexClicked(index)
                }
            }
        }

        Column {
            anchors.centerIn: parent
            visible: panel.playlist.length === 0
            spacing: 4
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "播放队列还是空的"
                color: Theme.cSub
                font.pixelSize: 10
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "去歌单或搜索里挑一首吧"
                color: Theme.cOff
                font.pixelSize: 8
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
        }
    }
}
