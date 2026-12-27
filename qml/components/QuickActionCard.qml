import QtQuick 2.12

// 首页快捷入口卡片：渐变底 + 半透明圆形图标 + 标题/副标题
Rectangle {
    id: root
    width: 0
    height: 46
    radius: 12
    clip: true
    color: Theme.gradientFrom

    signal clicked()

    property string icon: ""
    property string label: ""
    property string subtitle: ""
    property color gradFrom: Theme.gradientFrom
    property color gradTo: Theme.gradientTo

    gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: root.gradFrom }
        GradientStop { position: 1.0; color: root.gradTo }
    }

    scale: mouseArea.pressed ? 0.96 : 1.0
    Behavior on scale { NumberAnimation { duration: 80 } }

    // 柔和的高光圆
    Rectangle {
        width: 58
        height: 58
        radius: 29
        color: "#1AFFFFFF"
        anchors.right: parent.right
        anchors.rightMargin: -14
        anchors.verticalCenter: parent.verticalCenter
    }
    Rectangle {
        width: 30
        height: 30
        radius: 15
        color: "#22FFFFFF"
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
    }

    Row {
        anchors.fill: parent
        anchors.leftMargin: 9
        anchors.rightMargin: 8
        spacing: 8

        Rectangle {
            width: 28
            height: 28
            radius: 14
            color: "#2EFFFFFF"
            anchors.verticalCenter: parent.verticalCenter

            Text {
                anchors.centerIn: parent
                text: root.icon
                color: "white"
                font.pixelSize: root.icon.length > 1 ? Theme.fontTiny : Theme.fontBody
                font.bold: true
                font.family: Theme.fontFamily
            }
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 44
            spacing: 0

            Text {
                width: parent.width
                text: root.label
                color: "white"
                font.pixelSize: Theme.fontSmall
                font.bold: true
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Text {
                visible: root.subtitle !== ""
                width: parent.width
                text: root.subtitle
                color: "#CCFFFFFF"
                font.pixelSize: Theme.fontTiny
                font.family: Theme.fontFamily
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        anchors.margins: -2
        onClicked: root.clicked()
    }
}
