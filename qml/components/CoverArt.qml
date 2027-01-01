import QtQuick 2.12

// 圆角 / 圆形封面：Canvas 裁剪绘制（矩形 clip 无法做圆角裁剪）。
// 无封面或加载失败时显示渐变 + 音符占位。
Item {
    id: root
    property string source: ""
    property real radius: 8
    property bool circular: false
    property color fallbackA: "#2C5E8A"
    property color fallbackB: "#1A2E44"
    property string _loadedSource: ""

    implicitWidth: 36
    implicitHeight: 36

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
        visible: root.source.length === 0
        text: "♪"
        color: "#B3FFFFFF"
        font.family: Theme.fontFamily
        font.pixelSize: Math.max(8, Math.round(Math.min(root.width, root.height) * 0.42))
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        visible: root.source.length > 0 && available
        antialiasing: true

        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (!root.source) return
            if (!isImageLoaded(root.source)) {
                // 列表复用时释放上一张封面位图，避免 Canvas 隐含缓存累积
                if (root._loadedSource !== "" && root._loadedSource !== root.source)
                    unloadImage(root._loadedSource)
                loadImage(root.source)
                root._loadedSource = root.source
                return
            }
            var w = width
            var h = height
            ctx.save()
            ctx.beginPath()
            if (root.circular) {
                var r = Math.min(w, h) / 2
                ctx.arc(w / 2, h / 2, r, 0, Math.PI * 2, false)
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
            ctx.drawImage(root.source, 0, 0, w, h)
            ctx.restore()
        }

        onImageLoaded: requestPaint()
        onAvailableChanged: if (available) requestPaint()
    }

    // Canvas 不可用时的降级：不裁剪直接显示
    Image {
        anchors.fill: parent
        visible: root.source.length > 0 && !canvas.available
        source: root.source
        sourceSize.width: Math.round(root.width * 2)
        sourceSize.height: Math.round(root.height * 2)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
        opacity: 0.92
        layer.enabled: false
    }

    onSourceChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()
}
