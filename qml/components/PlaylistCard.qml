import QtQuick 2.12

// 推荐歌单卡片：圆角封面 + 播放量角标 + 标题
Item {
    id: root
    width: 64
    height: 82

    signal clicked()

    property string title: ""
    property string coverUrl: ""
    property string badgeText: ""
    property bool showBadge: false

    scale: mouseArea.pressed ? 0.96 : 1.0
    Behavior on scale { NumberAnimation { duration: 80 } }

    Rectangle {
        id: coverBox
        width: 60
        height: 60
        radius: 10
        anchors.horizontalCenter: parent.horizontalCenter
        color: Theme.bgTertiary
        clip: true

        // 无封面时的品牌渐变占位
        Rectangle {
            anchors.fill: parent
            visible: coverImage.status !== Image.Ready
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.withAlpha(Theme.primary, 0.55) }
                GradientStop { position: 1.0; color: Theme.gradientDeep }
            }
            Text {
                anchors.centerIn: parent
                text: "♪"
                color: "#CCFFFFFF"
                font.pixelSize: Theme.fontLarge
                font.family: Theme.fontFamily
            }
        }

        Image {
            id: coverImage
            anchors.fill: parent
            source: root.coverUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            sourceSize.width: 140
            sourceSize.height: 140
        }

        // 底部渐变压暗，让角标更清晰
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 24
            visible: root.showBadge && root.badgeText.length > 0
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#00000000" }
                GradientStop { position: 1.0; color: "#99000000" }
            }
        }

        Rectangle {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 4
            anchors.rightMargin: 4
            visible: root.showBadge && root.badgeText.length > 0
            width: badgeTextLabel.width + 12
            height: 15
            radius: 7
            color: "#99000000"

            Text {
                id: badgeTextLabel
                anchors.centerIn: parent
                text: "▷ " + root.badgeText
                color: "white"
                font.pixelSize: Theme.fontTiny
                font.family: Theme.fontFamily
            }
        }
    }

    Text {
        anchors.top: coverBox.bottom
        anchors.topMargin: 4
        width: parent.width
        text: root.title
        color: Theme.textPrimary
        font.pixelSize: Theme.fontTiny
        font.family: Theme.fontFamily
        elide: Text.ElideRight
        maximumLineCount: 1
        wrapMode: Text.NoWrap
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        anchors.margins: -2
        onClicked: root.clicked()
    }
}
