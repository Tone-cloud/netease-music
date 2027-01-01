import QtQuick 2.12
import "ImageUrl.js" as ImageUrl

// 圆角 / 圆形封面：按需加载 + 缩略图 CDN + Canvas 裁剪绘制。
// active=false（列表滚动/延迟加载）时卸载 Canvas 与位图，只保留渐变占位；
// 图片地址自动追加 ?param=WxH，避免下载原图；Canvas 复用 Qt 的 pixmap 缓存。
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

    readonly property bool ready: active && source.length > 0 && width > 0 && height > 0
    readonly property int px: Math.max(32, Math.round(Math.max(width, height) * 2))
    readonly property string imgUrl: ready ? ImageUrl.sized(source, px, px) : ""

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
        visible: root.showPlaceholder && root.source.length === 0
        text: "♪"
        color: "#B3FFFFFF"
        font.pixelSize: Math.max(8, Math.round(Math.min(root.width, root.height) * 0.42))
        font.family: Theme.fontFamily
        font.hintingPreference: Theme.textHinting
        renderType: Theme.textRender
    }

    Loader {
        id: canvasLoader
        anchors.fill: parent
        active: root.imgUrl.length > 0
        sourceComponent: Canvas {
            id: canvas
            anchors.fill: parent
            antialiasing: true

            property string loadedUrl: ""

            Component.onCompleted: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            onImageLoaded: requestPaint()

            Connections {
                target: root
                function onImgUrlChanged() {
                    if (canvasLoader.item) canvasLoader.item.requestPaint()
                }
                function onWidthChanged() { if (canvasLoader.item) canvasLoader.item.requestPaint() }
                function onHeightChanged() { if (canvasLoader.item) canvasLoader.item.requestPaint() }
            }

            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                if (!root.imgUrl) return
                if (!isImageLoaded(root.imgUrl)) {
                    if (loadedUrl !== "" && loadedUrl !== root.imgUrl) unloadImage(loadedUrl)
                    loadImage(root.imgUrl)
                    loadedUrl = root.imgUrl
                    return
                }
                var w = width
                var h = height
                ctx.save()
                ctx.beginPath()
                if (root.circular) {
                    ctx.arc(w / 2, h / 2, Math.min(w, h) / 2, 0, Math.PI * 2, false)
                } else {
                    var cr = Math.min(root.radius, w / 2, h / 2)
                    ctx.moveTo(cr, 0)
                    ctx.lineTo(w - cr, 0)
                    ctx.quadraticCurveTo(w, 0, w, cr)
                    ctx.lineTo(w, h - cr)
                    ctx.quadraticCurveTo(w, h, w - cr, h)
                    ctx.lineTo(cr, h)
                    ctx.quadraticCurveTo(0, h, 0, h - cr)
                    ctx.lineTo(0, cr)
                    ctx.quadraticCurveTo(0, 0, cr, 0)
                    ctx.closePath()
                }
                ctx.clip()
                ctx.drawImage(root.imgUrl, 0, 0, w, h)
                ctx.restore()
            }
        }
    }
}
