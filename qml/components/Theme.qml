pragma Singleton
import QtQuick 2.12

Item {
    // ── 双屏适配（参考 BiliPocket v2.0.0）──
    // 设计基准 320×170（2 代 YDP02X）；3 代 YDP03X 为 800×254。
    // main.qml 按根容器实际宽高同步 screenW / screenH / s（按高度缩放）。
    readonly property real designW: 320
    readonly property real designH: 170
    property real screenW: designW
    property real screenH: designH
    property real s: 1.0

    // 兼容旧属性名
    readonly property real screenWidth: screenW
    readonly property real screenHeight: screenH

    readonly property real aspect: screenH > 0 ? screenW / screenH : designW / designH
    readonly property bool wide: aspect > (designW / designH) * 1.25
    // 宽屏横条按高度放大后纵向更紧凑，sv 稍收一档
    readonly property real sv: wide ? s * 0.9 : s
    readonly property real contentW: Math.round((designW - 16) * s)
    readonly property real readableW: wide ? Math.min(screenW - px(24), 680) : Math.max(0, screenW - px(16))

    function px(v) { return Math.round(v * s) }
    function py(v) { return Math.round(v * sv) }
    function sp(v) { return Math.max(1, Math.round(v * s)) }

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

    // ── 字体尺寸（保留原 1.5 倍率，再乘屏幕缩放 s；320×170 下与原版逐像素一致）──
    readonly property real fontScale: 1.5
    function scaledFont(size) {
        return Math.round(size * fontScale * s)
    }
    readonly property int fontTiny: Math.round(7 * fontScale * s)
    readonly property int fontSmall: Math.round(8 * fontScale * s)
    readonly property int fontBody: Math.round(9 * fontScale * s)
    readonly property int fontNormal: Math.round(10 * fontScale * s)
    readonly property int fontMedium: Math.round(11 * fontScale * s)
    readonly property int fontLarge: Math.round(13 * fontScale * s)
    readonly property int fontTitle: Math.round(14 * fontScale * s)
    readonly property int fontHuge: Math.round(18 * fontScale * s)

    // ── 间距 ──
    readonly property int spacingTiny: px(2)
    readonly property int spacingSmall: px(4)
    readonly property int spacingNormal: px(6)
    readonly property int spacingMedium: px(8)
    readonly property int spacingLarge: px(12)
    readonly property int spacingXL: px(16)

    // 兼容旧属性名
    readonly property int spacingXS: spacingTiny
    readonly property int spacingS: spacingSmall
    readonly property int spacingM: spacingNormal
    readonly property int spacingL: spacingMedium

    // ── 圆角体系 ──
    readonly property int radiusTiny: px(2)
    readonly property int radiusSmall: px(4)
    readonly property int radiusMedium: px(6)
    readonly property int radiusLarge: px(10)
    readonly property int radiusXL: px(14)
    readonly property int radiusRound: 999

    // 兼容旧属性名
    readonly property int radiusS: radiusSmall
    readonly property int radiusM: radiusMedium
    readonly property int radiusL: radiusLarge

    // ── 列表/卡片布局 ──
    readonly property int cardWidth: px(105)
    readonly property int horizontalSkeletonCount: wide ? 5 : 3
    readonly property int listCacheBuffer: wide ? 960 : 640
    readonly property int listDisplayMargin: wide ? 240 : 160
    readonly property int pageShift: px(12)

    // ── 触摸最小点击区域 ──
    readonly property int touchMinSize: px(28)
    readonly property int buttonHeight: py(26)
    readonly property int buttonHeightLarge: py(30)

    // ── 标题栏/底部栏 ──
    readonly property int titleBarHeight: py(28)
    readonly property int tabBarHeight: py(28)

    // ── 动画时长 ──
    readonly property int animFast: 120
    readonly property int animNormal: 200
    readonly property int animSlow: 350
    readonly property int animPage: 300

    // ── 字体族：不再内置 15MB 字体文件，使用宿主字体（与 BiliPocket v2.0.0 一致）──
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
