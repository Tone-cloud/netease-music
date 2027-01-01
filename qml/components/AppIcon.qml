import QtQuick 2.12

// Lucide 线性图标（SVG data URI）。name 见 Theme.iconPaths
Image {
    id: icon
    property string name: ""
    property string color: Theme.cSub
    property real size: 12
    property bool filled: false

    width: size
    height: size
    source: name !== "" ? Theme.icoSource(name, String(color), size, filled) : ""
    sourceSize.width: Math.round(size * 2)
    sourceSize.height: Math.round(size * 2)
    smooth: true
    fillMode: Image.PreserveAspectFit
    asynchronous: false
}
