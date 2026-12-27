import QtQuick 2.12

// 统一的顶部栏：返回按钮 + 标题（带可选副标题）+ 右侧文字按钮
Item {
    id: bar
    width: parent ? parent.width : Theme.screenWidth
    height: Theme.titleBarHeight

    property string title: ""
    property string subtitle: ""
    property string actionText: ""
    property bool actionVisible: actionText !== ""
    property bool actionAccent: false
    property bool showBack: true
    property color titleColor: Theme.textPrimary

    signal backClicked()
    signal actionClicked()

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Theme.border
        opacity: 0.7
    }

    Rectangle {
        id: backBtn
        visible: bar.showBack
        width: 26
        height: 26
        radius: 13
        anchors.left: parent.left
        anchors.leftMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        color: backMouse.pressed ? Theme.withAlpha(Theme.primary, 0.35) : Theme.withAlpha(Theme.bgCard, 0.85)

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
            onClicked: bar.backClicked()
        }
    }

    Column {
        anchors.left: bar.showBack ? backBtn.right : parent.left
        anchors.leftMargin: bar.showBack ? 7 : 12
        anchors.right: action.left
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        Text {
            width: parent.width
            text: bar.title
            color: bar.titleColor
            font.pixelSize: Theme.fontBody
            font.bold: true
            font.family: Theme.fontFamily
            elide: Text.ElideRight
            maximumLineCount: 1
        }
        Text {
            visible: bar.subtitle !== ""
            width: parent.width
            text: bar.subtitle
            color: Theme.textTertiary
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }

    Rectangle {
        id: action
        visible: bar.actionVisible
        width: actionLabel.width + 18
        height: 22
        radius: 11
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        color: bar.actionAccent ? Theme.primary
                                : (actionMouse.pressed ? Theme.bgCardHover : Theme.bgCard)
        border.color: bar.actionAccent ? Theme.primary : Theme.borderLight
        border.width: 1

        Text {
            id: actionLabel
            anchors.centerIn: parent
            text: bar.actionText
            color: bar.actionAccent ? "white" : Theme.textSecondary
            font.pixelSize: Theme.fontTiny
            font.family: Theme.fontFamily
            font.bold: bar.actionAccent
        }
        MouseArea {
            id: actionMouse
            anchors.fill: parent
            anchors.margins: -3
            onClicked: bar.actionClicked()
        }
    }
}
