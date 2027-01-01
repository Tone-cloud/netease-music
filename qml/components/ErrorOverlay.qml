import QtQuick 2.12

Rectangle {
    id: errorRoot
    anchors.fill: parent
    color: Theme.bgOverlay
    visible: opacity > 0
    opacity: hasError ? 1 : 0
    z: 100

    property bool hasError: errorMessage.length > 0
    property string errorMessage: ""
    property string retryText: "重试"

    signal retryClicked()
    signal dismissed()

    Behavior on opacity { NumberAnimation { duration: Theme.animSlow; easing.type: Easing.OutCubic } }

    MouseArea { anchors.fill: parent; onClicked: {} }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width * 0.82, 252)
        height: errorCol.height + 28
        radius: 16
        color: Theme.bgSecondary
        border.color: Theme.redLine
        border.width: 1

        Column {
            id: errorCol
            anchors.centerIn: parent
            spacing: 10
            width: parent.width - 24

            Rectangle {
                width: 30
                height: 30
                radius: 15
                color: Theme.redSoft
                anchors.horizontalCenter: parent.horizontalCenter
                Text {
                    anchors.centerIn: parent
                    text: "!"
                    color: Theme.primaryLight
                    font.pixelSize: Theme.fontMedium
                    font.bold: true
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }

            Text {
                text: errorMessage
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.Wrap
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                maximumLineCount: 3
                elide: Text.ElideRight
                lineHeight: 1.2
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10

                Rectangle {
                    width: 74
                    height: 28
                    radius: 14
                    color: retryArea.pressed ? Theme.primaryDark : Theme.primary
                    Text {
                        text: retryText
                        color: "white"
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                        font.pixelSize: Theme.fontSmall
                        font.bold: true
                        anchors.centerIn: parent
                    }
                    MouseArea {
                        id: retryArea
                        anchors.fill: parent
                        anchors.margins: -2
                        onClicked: errorRoot.retryClicked()
                    }
                }

                Rectangle {
                    width: 74
                    height: 28
                    radius: 14
                    color: dismissArea.pressed ? Theme.bgCardHover : Theme.bgCard
                    border.color: Theme.borderLight
                    border.width: 1
                    Text {
                        text: "关闭"
                        color: Theme.textSecondary
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                        font.pixelSize: Theme.fontSmall
                        anchors.centerIn: parent
                    }
                    MouseArea {
                        id: dismissArea
                        anchors.fill: parent
                        anchors.margins: -2
                        onClicked: errorRoot.dismissed()
                    }
                }
            }
        }
    }
}
