import QtQuick 2.12
import "Icons.js" as Icons

// 图标统一走 BiliPocket 同款 Lucide 图标体系（Icons.js）。
// 名称沿用 Bili 命名（如 message-circle / folder-open / refresh-cw / trash-2 / clock-3），
// 同时保留少量兼容别名（message / book / refresh / trash / clock）。
Image {
    id: icon
    property string name: ""
    property var color: Theme.cSub
    property var cutout: "#FFFFFF"
    property real size: 12
    property bool filled: false

    readonly property int px: Math.max(1, Math.round(size))
    readonly property var ink: toInk(color)
    readonly property var cutoutInk: toInk(cutout)

    width: px
    height: px
    source: name !== "" ? Icons.source(name, ink, filled, cutoutInk, px) : ""
    // 与显示尺寸 1:1 栅格化，避免缩放发虚
    sourceSize.width: px
    sourceSize.height: px
    smooth: false
    fillMode: Image.PreserveAspectFit
    asynchronous: false

    // 把 #RRGGBB / #AARRGGBB / 颜色对象统一成 {r,g,b,a}（0..1）
    function toInk(c) {
        if (typeof c === "string") {
            var s = c.replace(/\s+/g, "")
            if (s === "white") return { r: 1, g: 1, b: 1, a: 1 }
            if (s === "black") return { r: 0, g: 0, b: 0, a: 1 }
            if (s.charAt(0) === "#") {
                if (s.length === 7) {
                    return {
                        r: parseInt(s.substr(1, 2), 16) / 255,
                        g: parseInt(s.substr(3, 2), 16) / 255,
                        b: parseInt(s.substr(5, 2), 16) / 255,
                        a: 1
                    }
                }
                if (s.length === 9) {
                    return {
                        a: parseInt(s.substr(1, 2), 16) / 255,
                        r: parseInt(s.substr(3, 2), 16) / 255,
                        g: parseInt(s.substr(5, 2), 16) / 255,
                        b: parseInt(s.substr(7, 2), 16) / 255
                    }
                }
            }
        }
        return c
    }
}
