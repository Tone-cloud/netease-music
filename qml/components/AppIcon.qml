import QtQuick 2.12

// Lucide 线性图标（SVG data URI）。name 见 Theme.iconPaths
Image {
    id: icon
    property string name: ""
    property var color: Theme.cSub
    property real size: 12
    property bool filled: false

    readonly property int px: Math.max(1, Math.round(size))
    width: px
    height: px
    source: name !== "" ? Theme.icoSource(name, String(color), px, filled) : ""
    // 与显示尺寸 1:1 栅格化，避免缩放发虚
    sourceSize.width: px
    sourceSize.height: px
    smooth: false
    fillMode: Image.PreserveAspectFit
    asynchronous: false
}
