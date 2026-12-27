import QtQuick 2.12

// 底部导航 Tab：选中态红色胶囊 + 顶部小圆点
Rectangle {
    id: root
    width: 56
    height: 26
    radius: 13
    color: mouseArea.pressed ? Theme.withAlpha(Theme.primary, 0.45)
                             : (selected ? Theme.withAlpha(Theme.primary, 0.16) : "transparent")

    signal clicked()

    property bool selected: false
    property string text: ""
    property string glyph: ""

    scale: mouseArea.pressed ? 0.93 : 1.0
    Behavior on scale { NumberAnimation { duration: 80 } }
    Behavior on color { ColorAnimation { duration: 100 } }

    Row {
        anchors.centerIn: parent
        spacing: 3

        Text {
            visible: root.glyph !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.glyph
            color: root.selected ? Theme.primaryLight : Theme.textTertiary
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.selected ? "white" : Theme.textSecondary
            font.pixelSize: Theme.fontTiny
            font.bold: root.selected
            font.family: Theme.fontFamily
        }
    }

    Rectangle {
        visible: root.selected
        width: 12
        height: 2
        radius: 1
        color: Theme.primary
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2
        anchors.horizontalCenter: parent.horizontalCenter
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        anchors.margins: -3
        onClicked: root.clicked()
    }
}
