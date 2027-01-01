import QtQuick 2.12

// 细圆角进度条：轨道 + 渐变填充 + 运行中的流光，用于下载/批量下载反馈。
Item {
    id: root
    property real value: 0
    property bool active: false
    property bool failed: false
    property real barHeight: 4
    property color trackColor: "#262C3C"
    property color fillFrom: "#FF8578"
    property color fillTo: "#E0453C"

    implicitWidth: 200
    implicitHeight: barHeight

    Rectangle {
        anchors.fill: parent
        radius: root.barHeight / 2
        color: root.trackColor
    }

    Rectangle {
        id: fillWrap
        height: parent.height
        radius: root.barHeight / 2
        width: root.value <= 0 ? 0
               : Math.max(root.barHeight, Math.min(1, root.value) * parent.width)
        visible: root.value > 0
        clip: true
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: root.failed ? "#B5403A" : root.fillFrom }
            GradientStop { position: 1.0; color: root.failed ? "#7E2824" : root.fillTo }
        }

        // 运行中的流光
        Rectangle {
            id: shine
            width: 24
            height: parent.height
            radius: root.barHeight / 2
            color: "#59FFFFFF"
            visible: root.active && root.value > 0 && root.value < 1
            x: -width
            NumberAnimation {
                target: shine
                property: "x"
                running: shine.visible
                from: -shine.width
                to: fillWrap.width
                duration: 1100
                loops: Animation.Infinite
                easing.type: Easing.InOutQuad
            }
        }
    }
}
