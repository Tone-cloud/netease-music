import QtQuick 2.12

// 统一顶栏（v3 暗色玻璃风）：返回胶囊 + 居中标题（可选副标题）+ 右侧文字胶囊
Item {
    id: bar
    width: parent ? parent.width : Theme.screenWidth
    height: 24

    property string title: ""
    property string subtitle: ""
    property string actionText: ""
    property bool actionVisible: actionText !== ""
    property bool actionAccent: false
    property bool showBack: true
    property color titleColor: Theme.cBright

    signal backClicked()
    signal actionClicked()

    Rectangle {
        id: backBtn
        visible: bar.showBack
        x: 5; y: 2; width: 24; height: 20; radius: 10
        color: backMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: Theme.cBorder
        AppIcon { anchors.centerIn: parent; size: 12; name: "chevron-left"; color: Theme.cText }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: bar.backClicked()
        }
    }

    Column {
        anchors.left: bar.showBack ? backBtn.right : parent.left
        anchors.leftMargin: 6
        anchors.right: action.visible ? action.left : parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: bar.title
            color: bar.titleColor
            font.pixelSize: bar.subtitle !== "" ? 10 : 11
            font.weight: Font.Medium
            font.family: Theme.fontFamily
            elide: Text.ElideRight
            maximumLineCount: 1
        }
        Text {
            visible: bar.subtitle !== ""
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: bar.subtitle
            color: Theme.cOff
            font.pixelSize: 7
            font.family: Theme.fontFamily
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }

    Rectangle {
        id: action
        visible: bar.actionVisible
        x: parent.width - width - 5
        y: 2
        width: actionLabel.implicitWidth + 20
        height: 20
        radius: 10
        color: bar.actionAccent ? Theme.cRed : (actionMouse.pressed ? Theme.cSurface2 : Theme.cSurface)
        border.width: 1
        border.color: bar.actionAccent ? Theme.cRed : Theme.cBorder

        Text {
            id: actionLabel
            anchors.centerIn: parent
            text: bar.actionText
            color: bar.actionAccent ? "#FFFFFF" : Theme.cSub
            font.pixelSize: 9
            font.weight: bar.actionAccent ? Font.Medium : Font.Normal
            font.family: Theme.fontFamily
        }
        MouseArea {
            id: actionMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: bar.actionClicked()
        }
    }
}
