pragma Singleton
import QtQuick 2.12

// 设计 token 与公共资源（固定 320×170，2 代词典笔 YDP02X）。
// 颜色、字号、渲染方式只在这里定义一次；页面直接引用 token。
Item {
    readonly property real screenWidth: 320
    readonly property real screenHeight: 170

    // ── 色彩（深色玻璃 + 网易云红，提高文字对比度）──
    readonly property color cBg:        "#07090E"
    readonly property color cSurface:   "#151925"
    readonly property color cSurface2:  "#202637"
    readonly property color cSurface3:  "#2B3247"
    readonly property color cBorder:    "#2B3142"
    readonly property color cBorderHi:  "#3D465C"
    readonly property color cText:      "#EDF0F7"
    readonly property color cBright:    "#FFFFFF"
    readonly property color cSub:       "#B7BCCB"
    readonly property color cOff:       "#8D94A8"
    readonly property color cRed:       "#E0453C"
    readonly property color cRedHi:     "#F05A50"
    readonly property color cRedSoft:   "#FF938A"
    readonly property color cRedTint:   "#351B1E"
    readonly property color cRedLine:   "#6B3237"
    readonly property color cGold:      "#F2B65F"
    readonly property color cGoldBg:    "#2C2213"
    readonly property color cGoldLine:  "#5F4820"
    readonly property color cGreen:     "#84D39C"
    readonly property color cGreenBg:   "#15281D"
    readonly property color cGreenLine: "#2E5238"
    readonly property color cBlue:      "#64AEF0"
    readonly property color cBlueBg:    "#16263A"
    readonly property color cBlueLine:  "#2C4C6E"
    readonly property color cLine:      "#232838"

    // ── 语义别名 ──
    readonly property color primary:      cRed
    readonly property color primaryLight: cRedHi
    readonly property color primaryDark:  "#C2332C"
    readonly property color redSoft:      cRedTint
    readonly property color redLine:      cRedLine
    readonly property color gold:         cGold
    readonly property color bgPrimary:    cBg
    readonly property color bgSecondary:  cSurface
    readonly property color bgTertiary:   cSurface2
    readonly property color bgCard:       "#1A1F2C"
    readonly property color bgCardHover:  "#242B3C"
    readonly property color bgOverlay:    "#E6070910"
    readonly property color border:       cBorder
    readonly property color borderLight:  cBorderHi
    readonly property color textPrimary:  cText
    readonly property color textSecondary: cSub
    readonly property color textTertiary: cOff
    readonly property color error:        "#FF6B63"
    readonly property color success:      cGreen
    readonly property color warning:      cGold

    // ── 字号（320×170 下的统一刻度）──
    readonly property int fsDisplay: 26
    readonly property int fsTitle:   15
    readonly property int fsHead:    13
    readonly property int fsBody:    11
    readonly property int fsSub:     10
    readonly property int fsCap:     9
    readonly property int fsMini:    8

    // 旧页面别名
    readonly property int fontTiny: 10
    readonly property int fontSmall: 11
    readonly property int fontBody: 12
    readonly property int fontMedium: 15
    readonly property int fontLarge: 18

    readonly property int titleBarHeight: 32
    readonly property int animSlow: 300
    readonly property string fontFamily: typeof qmlGlobal !== "undefined" && qmlGlobal.fontFamily
                                         ? qmlGlobal.fontFamily
                                         : "sans-serif"
    // 小字号用原生栅格化，避免距离场渲染发虚
    readonly property int textRender: Text.NativeRendering

    function withAlpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

    // ══════════════════════════════════════════════
    // 内联 SVG 图标 / 背景（data URI）
    // ══════════════════════════════════════════════
    // 图标路径为 Lucide 24 网格；结果按参数缓存，同一图标只编码一次。
    readonly property var iconPaths: ({
        "search": ["M11 3a8 8 0 1 0 0 16 8 8 0 0 0 0-16z", "M21 21l-4.34-4.34"],
        "log-out": ["M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4", "M16 17l5-5-5-5", "M21 12H9"],
        "chevron-left": ["M15 18l-6-6 6-6"],
        "chevron-right": ["M9 18l6-6-6-6"],
        "chevron-down": ["M6 9l6 6 6-6"],
        "chevron-up": ["m18 15-6-6-6 6"],
        "heart": ["M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4.05 3 5.5l7 7Z"],
        "message": ["M7.9 20A9 9 0 1 0 4 16.1L2 22Z"],
        "thumbs-up": ["M15 5.88 14 10h5.83a2 2 0 0 1 1.92 2.56l-2.33 8A2 2 0 0 1 17.5 22H4a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2h2.76a2 2 0 0 0 1.79-1.11L12 2a3.13 3.13 0 0 1 3 3.88", "M7 10v12"],
        "repeat": ["m17 2 4 4-4 4", "M3 11v-1a4 4 0 0 1 4-4h14", "m7 22-4-4 4-4", "M21 13v1a4 4 0 0 1-4 4H3"],
        "skip-back": ["M19 20 9 12l10-8v16z", "M5 19V5"],
        "skip-forward": ["M5 4l10 8-10 8V4z", "M19 5v14"],
        "play": ["M6 3l14 9-14 9V3z"],
        "pause": ["M7 4h3v16H7z", "M14 4h3v16h-3z"],
        "list": ["M8 6h13", "M8 12h13", "M8 18h13", "M3 6h.01", "M3 12h.01", "M3 18h.01"],
        "radio": ["M4.9 19.1a10 10 0 0 1 0-14.2", "M7.8 16.2a6 6 0 0 1 0-8.4", "M16.2 7.8a6 6 0 0 1 0 8.4", "M19.1 4.9a10 10 0 0 1 0 14.2", "M12 10a2 2 0 1 0 0 4 2 2 0 0 0 0-4z"],
        "download": ["M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4", "M7 10l5 5 5-5", "M12 15V3"],
        "send": ["m22 2-7 20-4-9-9-4Z", "M22 2 11 13"],
        "flame": ["M8.5 14.5A2.5 2.5 0 0 0 11 12c0-1.38-.5-2-1-3-1.072-2.143-.224-4.054 2-6 .5 2.5 2 4.9 4 6.5 2 1.6 3 3.5 3 5.5a7 7 0 1 1-14 0c0-1.153.433-2.294 1-3a2.5 2.5 0 0 0 2.5 2.5z"],
        "book": ["M12 7v14", "M3 18a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h5a4 4 0 0 1 4 4 4 4 0 0 1 4-4h5a1 1 0 0 1 1 1v13a1 1 0 0 1-1 1h-6a3 3 0 0 0-3 3 3 3 0 0 0-3-3z"],
        "moon": ["M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9z"],
        "headphones": ["M3 14h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-7a9 9 0 0 1 18 0v7a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3"],
        "dumbbell": ["m6.5 6.5 11 11", "m21 21-1-1", "m3 3 1 1", "m18 22 4-4", "m2 6 4-4", "m3 10 7-7", "m14 21 7-7"],
        "folder": ["M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"],
        "music": ["M9 18V5l12-2v13", "M9 18a3 3 0 1 1-6 0 3 3 0 0 1 6 0z", "M21 16a3 3 0 1 1-6 0 3 3 0 0 1 6 0z"],
        "refresh": ["M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8", "M21 3v5h-5", "M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16", "M8 16H3v5"],
        "x": ["M18 6 6 18", "m6 6 12 12"],
        "check": ["M20 6 9 17l-5-5"],
        "trash": ["M3 6h18", "M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6", "M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2", "M10 11v6", "M14 11v6"],
        "clock": ["M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20z", "M12 6v6l4 2"]
    })

    property var _icoCache: ({})
    property var _bgCache: ({})

    // 自实现 base64：不同 Qt 版本不一定有 Qt.btoa
    function b64(str) {
        var tbl = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        var out = []
        var n = str.length
        for (var i = 0; i < n; i += 3) {
            var c1 = str.charCodeAt(i) & 255
            var c2 = i + 1 < n ? (str.charCodeAt(i + 1) & 255) : 0
            var c3 = i + 2 < n ? (str.charCodeAt(i + 2) & 255) : 0
            out.push(tbl.charAt(c1 >> 2),
                     tbl.charAt(((c1 & 3) << 4) | (c2 >> 4)),
                     i + 1 < n ? tbl.charAt(((c2 & 15) << 2) | (c3 >> 6)) : "=",
                     i + 2 < n ? tbl.charAt(c3 & 63) : "=")
        }
        return out.join("")
    }

    function icoSource(name, color, size, filled) {
        var key = name + "|" + color + "|" + size + "|" + (filled ? 1 : 0)
        var hit = _icoCache[key]
        if (hit !== undefined) return hit

        var paths = iconPaths[name] || []
        var d = ""
        for (var i = 0; i < paths.length; ++i) d += '<path d="' + paths[i] + '"/>'
        var sw = 2
        if (size > 0 && size <= 11) sw = 2.3
        else if (size > 11 && size <= 15) sw = 2
        else if (size > 15) sw = 1.8
        var svg = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">'
                + '<g fill="' + (filled ? color : "none") + '" stroke="' + color + '" stroke-width="' + sw
                + '" stroke-linecap="round" stroke-linejoin="round">' + d + '</g></svg>'
        var src = "data:image/svg+xml;base64," + b64(svg)
        _icoCache[key] = src
        return src
    }

    // 0 = 常规深色底（右上红 / 左下蓝径向光）；1 = 播放页（叠加封面的暗化底）
    function bgSvg(kind) {
        if (kind === 1) {
            return '<svg xmlns="http://www.w3.org/2000/svg" width="320" height="170" viewBox="0 0 320 170" preserveAspectRatio="none">'
                 + '<defs>'
                 + '<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">'
                 + '<stop offset="0" stop-color="#0B0D13" stop-opacity="0.52"/>'
                 + '<stop offset="0.55" stop-color="#080A10" stop-opacity="0.84"/>'
                 + '<stop offset="1" stop-color="#06070B" stop-opacity="0.97"/></linearGradient>'
                 + '<radialGradient id="g1" cx="0.17" cy="0.42" r="0.62">'
                 + '<stop offset="0" stop-color="#E0453C" stop-opacity="0.26"/>'
                 + '<stop offset="1" stop-color="#E0453C" stop-opacity="0"/></radialGradient>'
                 + '<radialGradient id="g2" cx="0.92" cy="0.04" r="0.7">'
                 + '<stop offset="0" stop-color="#3B7BB8" stop-opacity="0.30"/>'
                 + '<stop offset="1" stop-color="#3B7BB8" stop-opacity="0"/></radialGradient>'
                 + '<radialGradient id="g3" cx="0.5" cy="1" r="0.7">'
                 + '<stop offset="0" stop-color="#000000" stop-opacity="0.55"/>'
                 + '<stop offset="1" stop-color="#000000" stop-opacity="0"/></radialGradient>'
                 + '</defs>'
                 + '<rect width="320" height="170" fill="url(#bg)"/>'
                 + '<rect width="320" height="170" fill="url(#g1)"/>'
                 + '<rect width="320" height="170" fill="url(#g2)"/>'
                 + '<rect width="320" height="170" fill="url(#g3)"/></svg>'
        }
        return '<svg xmlns="http://www.w3.org/2000/svg" width="320" height="170" viewBox="0 0 320 170" preserveAspectRatio="none">'
             + '<defs>'
             + '<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">'
             + '<stop offset="0" stop-color="#141824"/><stop offset="1" stop-color="#06080D"/></linearGradient>'
             + '<radialGradient id="g1" cx="0.86" cy="-0.04" r="0.72">'
             + '<stop offset="0" stop-color="#E0453C" stop-opacity="0.18"/>'
             + '<stop offset="1" stop-color="#E0453C" stop-opacity="0"/></radialGradient>'
             + '<radialGradient id="g2" cx="0.02" cy="1" r="0.72">'
             + '<stop offset="0" stop-color="#3B7BB8" stop-opacity="0.16"/>'
             + '<stop offset="1" stop-color="#3B7BB8" stop-opacity="0"/></radialGradient>'
             + '</defs>'
             + '<rect width="320" height="170" fill="url(#bg)"/>'
             + '<rect width="320" height="170" fill="url(#g1)"/>'
             + '<rect width="320" height="170" fill="url(#g2)"/></svg>'
    }

    function bgSource(kind) {
        var key = String(kind)
        var hit = _bgCache[key]
        if (hit !== undefined) return hit
        var src = "data:image/svg+xml;base64," + b64(bgSvg(kind))
        _bgCache[key] = src
        return src
    }
}
