pragma Singleton
import QtQuick 2.12

// 设计 token 与公共资源（固定 320×170，2 代词典笔 YDP02X）。
// 中性底色与层级对齐 BiliPocket，主色保留网易云红；字号与渲染方式只在这里定义一次。
Item {
    readonly property real screenWidth: 320
    readonly property real screenHeight: 170

    // ── 色彩（Bili 中性深色 + 网易云红）──
    readonly property color cBg:        "#0D0E14"
    readonly property color cSurface:   "#1A1B21"
    readonly property color cSurface2:  "#24262D"
    readonly property color cSurface3:  "#2E3039"
    readonly property color cBorder:    "#2C2D34"
    readonly property color cBorderHi:  "#3A3C46"
    readonly property color cText:      "#E2E5EC"
    readonly property color cBright:    "#F7F8FB"
    readonly property color cSub:       "#AEB1BA"
    readonly property color cOff:       "#8F929C"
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
    readonly property color cLine:      "#24262D"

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
    readonly property color bgCard:       "#1A1B21"
    readonly property color bgCardHover:  "#252832"
    readonly property color bgOverlay:    "#CC0D0E14"
    readonly property color border:       cBorder
    readonly property color borderLight:  cBorderHi
    readonly property color textPrimary:  cText
    readonly property color textSecondary: cSub
    readonly property color textTertiary: cOff
    readonly property color error:        "#FF6B63"
    readonly property color success:      cGreen
    readonly property color warning:      cGold

    // ── 字号（320×170 下的统一刻度）──
    // 小字号清晰度：全部取整像素（配合 QtRendering + PreferNoHinting），
    // 8px 以下小字在深色底上易糊，最小档提升到 9px 并提高次要文字对比度。
    readonly property int fsDisplay: 26
    readonly property int fsTitle:   15
    readonly property int fsHead:    13
    readonly property int fsBody:    11
    readonly property int fsSub:     10
    readonly property int fsCap:     9
    readonly property int fsMini:    9

    // 旧页面别名
    readonly property int fontTiny: 10
    readonly property int fontSmall: 11
    readonly property int fontBody: 12
    readonly property int fontMedium: 15
    readonly property int fontLarge: 18

    // 与 BiliPocket 一致的 28px 紧凑标题栏
    readonly property int titleBarHeight: 28
    readonly property int animFast: 120
    readonly property int animNormal: 200
    readonly property int animSlow: 350

    // 与 BiliPocket 相同的字体族来源
    readonly property string fontFamily: typeof qmlGlobal !== "undefined" && qmlGlobal.fontFamily
                                         ? qmlGlobal.fontFamily
                                         : "sans-serif"
    // 与 Bili 一致：QtRendering + PreferNoHinting，避免小字号笔画粗细不均
    readonly property int textRender: Text.QtRendering
    readonly property int textHinting: Font.PreferNoHinting

    function withAlpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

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

    // 0 = 常规深色底；1 = 播放页（叠加封面的暗化底）
    function bgSvg(kind) {
        if (kind === 1) {
            return '<svg xmlns="http://www.w3.org/2000/svg" width="320" height="170" viewBox="0 0 320 170" preserveAspectRatio="none">'
                 + '<defs>'
                 + '<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">'
                 + '<stop offset="0" stop-color="#11131A" stop-opacity="0.55"/>'
                 + '<stop offset="0.55" stop-color="#0D0E14" stop-opacity="0.86"/>'
                 + '<stop offset="1" stop-color="#090A0F" stop-opacity="0.97"/></linearGradient>'
                 + '<radialGradient id="g1" cx="0.17" cy="0.42" r="0.62">'
                 + '<stop offset="0" stop-color="#E0453C" stop-opacity="0.22"/>'
                 + '<stop offset="1" stop-color="#E0453C" stop-opacity="0"/></radialGradient>'
                 + '<radialGradient id="g2" cx="0.92" cy="0.04" r="0.7">'
                 + '<stop offset="0" stop-color="#3B7BB8" stop-opacity="0.22"/>'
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
             + '<stop offset="0" stop-color="#12141B"/><stop offset="1" stop-color="#0B0C11"/></linearGradient>'
             + '<radialGradient id="g1" cx="0.86" cy="-0.04" r="0.72">'
             + '<stop offset="0" stop-color="#E0453C" stop-opacity="0.13"/>'
             + '<stop offset="1" stop-color="#E0453C" stop-opacity="0"/></radialGradient>'
             + '<radialGradient id="g2" cx="0.02" cy="1" r="0.72">'
             + '<stop offset="0" stop-color="#3B7BB8" stop-opacity="0.11"/>'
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
