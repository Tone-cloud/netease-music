pragma Singleton
import QtQuick 2.12

Item {
    // ── 固定 320×170（2 代词典笔 YDP02X），不做双屏缩放 ──
    readonly property real designW: 320
    readonly property real designH: 170
    readonly property real screenW: designW
    readonly property real screenH: designH
    readonly property real screenWidth: designW
    readonly property real screenHeight: designH

    // 保留这些函数是为了调用点统一；固定 1:1，不改尺寸
    function px(v) { return Math.round(v) }
    function py(v) { return Math.round(v) }
    function sp(v) { return Math.max(1, Math.round(v)) }

    // ── 主题色（网易云红 + BiliPocket 风格深色中性底）──
    readonly property color primary: "#D93A3A"
    readonly property color primaryLight: "#F06A6A"
    readonly property color primaryDark: "#8F1F1F"
    readonly property color primaryGlow: "#26D93A3A"
    readonly property color accent: "#E8453C"

    // ── 品牌渐变（网易云红 → 亮红）──
    readonly property color gradientFrom: "#C62F2F"
    readonly property color gradientTo: "#E8453C"
    readonly property color gradientDeep: "#7A1414"
    readonly property color shadowColor: "#33000000"

    // ── 背景色 ──
    readonly property color bgPrimary: "#0D0E14"
    readonly property color bgSecondary: "#181920"
    readonly property color bgTertiary: "#23252D"
    readonly property color bgCard: "#1A1B22"
    readonly property color bgCardHover: "#262935"
    readonly property color bgInput: "#242731"
    readonly property color bgOverlay: "#C20D0E14"

    // ── 文字颜色 ──
    readonly property color textPrimary: "#DADCE3"
    readonly property color textSecondary: "#A5A7B0"
    readonly property color textTertiary: "#777A84"
    readonly property color textOnPrimary: "#FFFFFF"
    readonly property color textLink: "#F06A6A"

    // ── 边框/分割线 ──
    readonly property color border: "#2C2D34"
    readonly property color borderLight: "#3A3C46"
    readonly property color divider: "#24262D"

    // ── 状态色 ──
    readonly property color error: "#FF5252"
    readonly property color success: "#66BB6A"
    readonly property color warning: "#FFA726"

    // ── 字体尺寸（沿用原 1.5 倍率，320×170 下与原版逐像素一致）──
    readonly property real fontScale: 1.5
    function scaledFont(size) {
        return Math.round(size * fontScale)
    }
    readonly property int fontTiny: Math.round(7 * fontScale)
    readonly property int fontSmall: Math.round(8 * fontScale)
    readonly property int fontBody: Math.round(9 * fontScale)
    readonly property int fontNormal: Math.round(10 * fontScale)
    readonly property int fontMedium: Math.round(11 * fontScale)
    readonly property int fontLarge: Math.round(13 * fontScale)
    readonly property int fontTitle: Math.round(14 * fontScale)
    readonly property int fontHuge: Math.round(18 * fontScale)

    // ── 间距 ──
    readonly property int spacingTiny: 2
    readonly property int spacingSmall: 4
    readonly property int spacingNormal: 6
    readonly property int spacingMedium: 8
    readonly property int spacingLarge: 12
    readonly property int spacingXL: 16

    // 兼容旧属性名
    readonly property int spacingXS: spacingTiny
    readonly property int spacingS: spacingSmall
    readonly property int spacingM: spacingNormal
    readonly property int spacingL: spacingMedium

    // ── 圆角体系 ──
    readonly property int radiusTiny: 2
    readonly property int radiusSmall: 4
    readonly property int radiusMedium: 6
    readonly property int radiusLarge: 10
    readonly property int radiusXL: 14
    readonly property int radiusRound: 999

    // 兼容旧属性名
    readonly property int radiusS: radiusSmall
    readonly property int radiusM: radiusMedium
    readonly property int radiusL: radiusLarge

    // ── 列表/卡片布局 ──
    readonly property int cardWidth: 105
    readonly property int listCacheBuffer: 640
    readonly property int listDisplayMargin: 160

    // ── 触摸最小点击区域 ──
    readonly property int touchMinSize: 28
    readonly property int buttonHeight: 26
    readonly property int buttonHeightLarge: 30

    // ── 标题栏/底部栏 ──
    readonly property int titleBarHeight: 28
    readonly property int tabBarHeight: 28

    // ── 动画时长 ──
    readonly property int animFast: 120
    readonly property int animNormal: 200
    readonly property int animSlow: 350
    readonly property int animPage: 300

    // ── 字体族：不内置字体文件，使用宿主字体 ──
    readonly property string fontFamily: typeof qmlGlobal !== "undefined" && qmlGlobal.fontFamily
                                         ? qmlGlobal.fontFamily
                                         : "sans-serif"

    // ── 工具函数 ──
    function withAlpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    function lighten(c, factor) {
        return Qt.lighter(c, 1.0 + factor);
    }

    function darken(c, factor) {
        return Qt.darker(c, 1.0 + factor);
    }
}
