pragma Singleton
import QtQuick 2.12

Item {
    // ── 固定 320×170（2 代词典笔 YDP02X）──
    readonly property real designW: 320
    readonly property real designH: 170
    readonly property real screenW: designW
    readonly property real screenH: designH
    readonly property real screenWidth: designW
    readonly property real screenHeight: designH

    // 固定 1:1，保留函数方便调用点统一
    function px(v) { return Math.round(v) }
    function py(v) { return Math.round(v) }
    function sp(v) { return Math.max(1, Math.round(v)) }

    // ── 网易云音乐品牌色 ──
    readonly property color primary: "#C62F2F"          // 网易云红
    readonly property color primaryLight: "#E85A57"
    readonly property color primaryDark: "#8E1B1B"
    readonly property color primaryGlow: "#33C62F2F"
    readonly property color accent: "#F04A4A"
    readonly property color redSoft: "#2A1618"           // 暗底上的红色柔和底
    readonly property color redLine: "#4A2426"
    readonly property color gold: "#E5B567"

    // ── 品牌渐变 ──
    readonly property color gradientFrom: "#D43A3A"
    readonly property color gradientTo: "#A61F1F"
    readonly property color gradientDeep: "#6E1414"
    readonly property color gradientWarmFrom: "#E8653D"
    readonly property color gradientWarmTo: "#C22A2A"
    readonly property color gradientNightFrom: "#4A1D2E"
    readonly property color gradientNightTo: "#22132A"
    readonly property color shadowColor: "#40000000"

    // ── 深色中性底 ──
    readonly property color bgPrimary: "#0C0D12"
    readonly property color bgSecondary: "#15161D"
    readonly property color bgTertiary: "#1F212B"
    readonly property color bgCard: "#181A22"
    readonly property color bgCardHover: "#242733"
    readonly property color bgInput: "#20232E"
    readonly property color bgOverlay: "#CC07080C"
    readonly property color surfaceHigh: "#262935"
    readonly property color divider: "#23252F"

    // ── 文字 ──
    readonly property color textPrimary: "#F2F3F7"
    readonly property color textSecondary: "#A7AAB6"
    readonly property color textTertiary: "#6F7382"
    readonly property color textOnPrimary: "#FFFFFF"
    readonly property color textLink: "#F08A86"

    // ── 边框 ──
    readonly property color border: "#2A2C37"
    readonly property color borderLight: "#383B49"

    // ── 状态色 ──
    readonly property color error: "#FF5A5A"
    readonly property color success: "#5BCB7E"
    readonly property color warning: "#F5B942"

    // ── 字体尺寸（沿用 1.5 倍率）──
    readonly property real fontScale: 1.5
    function scaledFont(size) { return Math.round(size * fontScale) }
    readonly property int fontTiny: Math.round(7 * fontScale)      // 11
    readonly property int fontSmall: Math.round(8 * fontScale)     // 12
    readonly property int fontBody: Math.round(9 * fontScale)      // 14
    readonly property int fontNormal: Math.round(10 * fontScale)   // 15
    readonly property int fontMedium: Math.round(11 * fontScale)   // 17
    readonly property int fontLarge: Math.round(13 * fontScale)    // 20
    readonly property int fontTitle: Math.round(14 * fontScale)    // 21
    readonly property int fontHuge: Math.round(18 * fontScale)     // 27

    // ── 间距 ──
    readonly property int spacingTiny: 2
    readonly property int spacingSmall: 4
    readonly property int spacingNormal: 6
    readonly property int spacingMedium: 8
    readonly property int spacingLarge: 12
    readonly property int spacingXL: 16
    readonly property int spacingXS: spacingTiny
    readonly property int spacingS: spacingSmall
    readonly property int spacingM: spacingNormal
    readonly property int spacingL: spacingMedium

    // ── 圆角 ──
    readonly property int radiusTiny: 2
    readonly property int radiusSmall: 4
    readonly property int radiusMedium: 6
    readonly property int radiusLarge: 10
    readonly property int radiusXL: 14
    readonly property int radiusRound: 999
    readonly property int radiusS: radiusSmall
    readonly property int radiusM: radiusMedium
    readonly property int radiusL: radiusLarge

    // ── 列表 ──
    readonly property int cardWidth: 72
    readonly property int listCacheBuffer: 640
    readonly property int listDisplayMargin: 160

    // ── 触控 ──
    readonly property int touchMinSize: 28
    readonly property int buttonHeight: 28
    readonly property int buttonHeightLarge: 32

    // ── 栏高 ──
    readonly property int titleBarHeight: 28
    readonly property int tabBarHeight: 32

    // ── 动画 ──
    readonly property int animFast: 120
    readonly property int animNormal: 200
    readonly property int animSlow: 350
    readonly property int animPage: 300

    // ── 字体族（使用宿主字体，不内置字体文件）──
    readonly property string fontFamily: typeof qmlGlobal !== "undefined" && qmlGlobal.fontFamily
                                         ? qmlGlobal.fontFamily
                                         : "sans-serif"

    function withAlpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }
    function lighten(c, factor) { return Qt.lighter(c, 1.0 + factor); }
    function darken(c, factor) { return Qt.darker(c, 1.0 + factor); }
}
