import QtQuick 2.12

// 圆角 / 圆形封面：异步 Image + 内置 image provider（image://netease/...）。
// · 下载 / 解码 / 缩放 / 圆角裁剪都在 C++ 线程池里完成，带内存与磁盘缓存，不再占用 UI 线程。
// · 使用原生 Image（Qt 场景图纹理缓存）而不是 Canvas.loadImage：滚动、回收、离屏都不会
//   丢失已加载的位图，彻底避免列表滚动后封面变成纯色渐变底的问题。
// · active 仅保留兼容（历史调用点会传），不影响已加载图片的显示。
Item {
    id: root
    property string source: ""
    property bool active: true
    property bool showPlaceholder: true
    property real radius: 8
    property bool circular: false
    property color fallbackA: "#2C5E8A"
    property color fallbackB: "#1A2E44"

    implicitWidth: 36
    implicitHeight: 36

    readonly property bool hasSource: source.length > 0
    // 目标像素：按控件尺寸放大一点保证清晰度，封顶 320 控制内存
    readonly property int px: {
        var s = Math.max(width, height)
        if (s <= 0) return 96
        return Math.max(48, Math.min(320, Math.round(s * 1.75)))
    }
    readonly property string imageSource: {
        var s = root.source
        if (!s || s.length === 0 || root.width <= 0 || root.height <= 0) return ""
        // 本地 / qrc 资源直接交给 Image
        if (s.indexOf("qrc:") === 0 || s.indexOf("file:") === 0) return s
        var mode = root.circular
                ? "c"
                : ("r" + Math.round(Math.max(0, root.radius) * root.px / Math.max(root.width, root.height)))
        return "image://netease/" + root.px + "/" + mode + "/" + encodeURIComponent(s)
    }

    // 渐变底：加载中与加载失败时显示，图片就绪后由 Image 覆盖
    Rectangle {
        anchors.fill: parent
        radius: root.circular ? Math.min(width, height) / 2 : root.radius
        gradient: Gradient {
            GradientStop { position: 0.0; color: root.fallbackA }
            GradientStop { position: 1.0; color: root.fallbackB }
        }
    }

    Text {
        anchors.centerIn: parent
        visible: root.showPlaceholder && !root.hasSource
        text: "♪"
        color: "#B3FFFFFF"
        font.pixelSize: Math.max(9, Math.round(Math.min(root.width, root.height) * 0.42))
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
    }

    Image {
        id: img
        anchors.fill: parent
        source: root.imageSource
        asynchronous: true
        cache: true
        smooth: true
        mipmap: false
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: root.px
        sourceSize.height: root.px
        visible: status === Image.Ready
        opacity: status === Image.Ready ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 80; easing.type: Easing.OutQuad } }
    }
}
