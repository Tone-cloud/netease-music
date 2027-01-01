import QtQuick 2.12
import "."

// 统一顶栏（Bili 紧凑规格）：28px 高，返回圆钮 + 标题（可带副标题）+ 右侧操作按钮。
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
        x: 4; y: 2; width: 30; height: 24; radius: 12
        color: backMouse.pressed ? Theme.withAlpha(Theme.primary, 0.20) : Theme.bgSecondary
        border.width: 1
        border.color: backMouse.pressed ? Theme.primary : Theme.border
        scale: backMouse.pressed ? 0.93 : 1.0
        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        AppIcon { anchors.centerIn: parent; size: 14; name: "chevron-left"; color: Theme.cText }
        MouseArea {
            id: backMouse
            anchors.fill: parent
            anchors.margins: -4
            onClicked: bar.backClicked()
        }
    }

    Column {
        anchors.left: bar.showBack ? backBtn.right : parent.left
        anchors.leftMargin: bar.showBack ? 6 : 8
        anchors.right: action.visible ? action.left : parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: bar.title
            color: bar.titleColor
            font.pixelSize: bar.subtitle !== "" ? Theme.fsBody : Theme.fsHead
            font.weight: Font.Medium
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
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
            font.pixelSize: Theme.fsMini
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }

    Rectangle {
        id: action
        visible: bar.actionVisible
        x: parent.width - width - 6
        y: 2
        width: bar.actionIcon !== "" && bar.actionText === "" ? 28
               : Math.max(30, actionLabel.implicitWidth + (bar.actionIcon !== "" ? 34 : 18))
        height: 24
        radius: 12
        color: bar.actionAccent ? Theme.cRed : (actionMouse.pressed ? Theme.border : Theme.bgSecondary)
        border.width: 1
        border.color: bar.actionAccent ? Theme.cRed : Theme.border

        Row {
            anchors.centerIn: parent
            spacing: 3
            AppIcon {
                visible: bar.actionIcon !== ""
                anchors.verticalCenter: parent.verticalCenter
                size: 12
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
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
        }
        MouseArea {
            id: actionMouse
            anchors.fill: parent
            anchors.margins: -4
            onClicked: bar.actionClicked()
        }
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Theme.withAlpha(Theme.cBorder, 0.6)
    }
}
