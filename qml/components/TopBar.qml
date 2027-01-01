import QtQuick 2.12
import "."

// 统一顶栏：返回胶囊 + 标题（可带副标题）+ 右侧操作按钮（文字或图标）。
Item {
    id: bar
    width: parent ? parent.width : Theme.screenWidth
    height: Theme.titleBarHeight

    property string title: ""
    property string subtitle: ""
    property string actionText: ""
    property string actionIcon: ""
    property bool actionVisible: actionText !== "" || actionIcon !== ""
    property bool actionAccent: false
    property bool showBack: true
    property color titleColor: Theme.cBright

    signal backClicked()
    signal actionClicked()

    Rectangle {
        id: backBtn
        visible: bar.showBack
        x: 8; y: 3; width: 28; height: 26; radius: 13
        color: backMouse.pressed ? Theme.cSurface2 : Theme.cSurface
        border.width: 1; border.color: Theme.cBorder
        AppIcon { anchors.centerIn: parent; size: 14; name: "chevron-left"; color: Theme.cText }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: bar.backClicked()
        }
    }

    Column {
        anchors.left: bar.showBack ? backBtn.right : parent.left
        anchors.leftMargin: bar.showBack ? 8 : 10
        anchors.right: action.visible ? action.left : parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: bar.title
            color: bar.titleColor
            font.pixelSize: bar.subtitle !== "" ? Theme.fsHead : Theme.fsTitle
            font.weight: Font.DemiBold
            font.family: Theme.fontFamily
            renderType: Theme.textRender
            elide: Text.ElideRight
            maximumLineCount: 1
        }
        Text {
            visible: bar.subtitle !== ""
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: bar.subtitle
            color: Theme.cOff
            font.pixelSize: Theme.fsCap
            font.family: Theme.fontFamily
            renderType: Theme.textRender
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }

    Rectangle {
        id: action
        visible: bar.actionVisible
        x: parent.width - width - 8
        y: 3
        width: bar.actionIcon !== "" && bar.actionText === "" ? 28
               : Math.max(30, actionLabel.implicitWidth + (bar.actionIcon !== "" ? 36 : 20))
        height: 26
        radius: 13
        color: bar.actionAccent ? Theme.cRed : (actionMouse.pressed ? Theme.cSurface2 : Theme.cSurface)
        border.width: 1
        border.color: bar.actionAccent ? Theme.cRed : Theme.cBorder

        Row {
            anchors.centerIn: parent
            spacing: 3
            AppIcon {
                visible: bar.actionIcon !== ""
                anchors.verticalCenter: parent.verticalCenter
                size: 13
                name: bar.actionIcon
                color: bar.actionAccent ? "#FFFFFF" : Theme.cText
            }
            Text {
                id: actionLabel
                visible: bar.actionText !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: bar.actionText
                color: bar.actionAccent ? "#FFFFFF" : Theme.cText
                font.pixelSize: Theme.fsSub
                font.weight: bar.actionAccent ? Font.Medium : Font.Normal
                font.family: Theme.fontFamily
                renderType: Theme.textRender
            }
        }
        MouseArea {
            id: actionMouse
            anchors.fill: parent
            anchors.margins: -2
            onClicked: bar.actionClicked()
        }
    }
}
