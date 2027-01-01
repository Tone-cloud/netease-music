import QtQuick 2.12
import ".."

// 轻骨架占位（零动画 / 零 Canvas）：列表首帧先占位，数据到达后替换。
Item {
    id: skeleton

    // "song" | "comment" | "list"
    property string variant: "song"
    property int count: 3
    clip: true

    readonly property color barStrong: Theme.withAlpha(Theme.cSub, 0.24)
    readonly property color barNormal: Theme.withAlpha(Theme.cSub, 0.16)
    readonly property color barSoft: Theme.withAlpha(Theme.cSub, 0.10)
    readonly property int rowHeight: variant === "comment" ? 64 : 40

    Column {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 4

        Repeater {
            model: skeleton.visible ? skeleton.count : 0

            Rectangle {
                width: parent.width
                height: skeleton.rowHeight
                radius: 9
                color: Theme.bgSecondary
                border.width: 1
                border.color: Theme.withAlpha(Theme.border, 0.8)

                // 封面 / 头像占位
                Rectangle {
                    x: skeleton.variant === "comment" ? 8 : 6
                    y: skeleton.variant === "comment" ? 8 : 6
                    width: skeleton.variant === "comment" ? 24 : 28
                    height: width
                    radius: skeleton.variant === "comment" ? width / 2 : 7
                    color: Theme.bgTertiary
                }
                // 主标题
                Rectangle {
                    x: skeleton.variant === "comment" ? 40 : 42
                    y: skeleton.variant === "comment" ? 10 : 8
                    width: Math.max(60, (parent.width - x - 16) * 0.62)
                    height: 8
                    radius: 4
                    color: skeleton.barStrong
                }
                // 副标题
                Rectangle {
                    x: skeleton.variant === "comment" ? 40 : 42
                    y: skeleton.variant === "comment" ? 24 : 22
                    width: Math.max(44, (parent.width - x - 16) * 0.42)
                    height: 7
                    radius: 3.5
                    color: skeleton.barSoft
                }
                // 评论正文第二行 / 列表附加信息
                Rectangle {
                    visible: skeleton.variant === "comment"
                    x: 40
                    y: 40
                    width: Math.max(70, parent.width - 56)
                    height: 7
                    radius: 3.5
                    color: skeleton.barNormal
                }
                Rectangle {
                    visible: skeleton.variant === "comment"
                    x: 40
                    y: 53
                    width: Math.max(40, (parent.width - 56) * 0.45)
                    height: 6
                    radius: 3
                    color: skeleton.barSoft
                }
            }
        }
    }
}
