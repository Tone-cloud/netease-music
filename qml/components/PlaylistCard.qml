import QtQuick 2.12

Rectangle {
    id: root
    width: Theme.px(70)
    height: Theme.px(92)
    color: Theme.bgCard
    radius: Theme.radiusMedium
    border.color: Theme.borderLight
    border.width: 0.5

    signal clicked()

    property string title: ""
    property string coverUrl: ""
    property string badgeText: ""
    property bool showBadge: false

    scale: mouseArea.pressed ? 0.97 : 1.0
    Behavior on scale { NumberAnimation { duration: 80 } }

    Column {
        anchors.fill: parent
        anchors.margins: Theme.px(4)
        spacing: Theme.px(4)

        Rectangle {
            width: parent.width
            height: Theme.px(58)
            radius: Theme.px(8)
            clip: true
            color: Theme.bgSecondary

            Image {
                anchors.fill: parent
                source: root.coverUrl
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                sourceSize.width: Theme.px(120)
                sourceSize.height: Theme.px(120)
            }

            Rectangle {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: Theme.px(4)
                anchors.rightMargin: Theme.px(4)
                width: badgeTextLabel.width + Theme.px(10)
                height: Theme.px(16)
                radius: Theme.px(8)
                color: "#99000000"
                visible: root.showBadge && root.badgeText.length > 0

                Text {
                    id: badgeTextLabel
                    anchors.centerIn: parent
                    text: root.badgeText
                    color: "white"
                    font.pixelSize: Theme.fontTiny
                    font.family: Theme.fontFamily
                    font.bold: true
                }
            }
        }

        Text {
            text: root.title
            color: Theme.textPrimary
            font.pixelSize: Theme.fontSmall
            font.family: Theme.fontFamily
            elide: Text.ElideRight
            width: parent.width
            maximumLineCount: 1
            wrapMode: Text.NoWrap
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        anchors.margins: Theme.px(-2)
        onClicked: root.clicked()
    }
}
