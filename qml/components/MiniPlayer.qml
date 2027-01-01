import QtQuick 2.12
import "."

// 底部常驻 Mini 播放控制栏（首页 / 发现 / 搜索）：y=140 h=30
Item {
    id: mini
    width: 320
    height: 30

    property var song: null
    property string playState: "idle"
    property real progress: 0.0
    property int queueCount: 0

    signal openPlayer()
    signal prevClicked()
    signal playPauseClicked()
    signal nextClicked()
    signal queueClicked()

    readonly property bool hasSong: song !== null && song !== undefined
    readonly property bool playing: playState === "playing"

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#12141C" }
            GradientStop { position: 1.0; color: "#0B0D13" }
        }
    }
    Rectangle { width: parent.width; height: 1; color: Theme.cLine }
    Rectangle {
        width: parent.width * Math.max(0, Math.min(1, mini.progress))
        height: 1
        color: Theme.cRed
        visible: mini.hasSong
    }

    // 空白区域点击 → 播放页
    MouseArea {
        anchors.fill: parent
        onClicked: mini.openPlayer()
    }

    CoverArt {
        x: 8; y: 4; width: 22; height: 22; radius: 6
        source: mini.hasSong && mini.song.cover ? mini.song.cover : ""
        visible: mini.hasSong
    }
    Rectangle {
        x: 8; y: 4; width: 22; height: 22; radius: 11
        visible: !mini.hasSong
        color: Theme.cSurface2
        border.color: Theme.cBorder
        border.width: 1
        Text {
            anchors.centerIn: parent
            text: "♪"
            color: Theme.cOff
            font.pixelSize: 10
            font.family: Theme.fontFamily
        }
    }

    Text {
        x: 36; y: 2; width: 160
        text: mini.hasSong ? (mini.song.name || "未知歌曲") : "选择一首歌开始播放"
        color: mini.hasSong ? Theme.cBright : Theme.cSub
        font.pixelSize: 10
        font.weight: Font.Medium
        font.family: Theme.fontFamily
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Text {
        x: 36; y: 15; width: 160
        text: mini.hasSong
              ? ((mini.song.artist || "未知歌手") + (mini.song.album ? " · " + mini.song.album : ""))
              : ("网易云音乐 · 队列 " + mini.queueCount + " 首")
        color: Theme.cSub
        font.pixelSize: 7
        font.family: Theme.fontFamily
        elide: Text.ElideRight
        maximumLineCount: 1
    }

    // 上一首
    AppIcon {
        x: 203; y: 6; width: 18; height: 18; size: 18
        name: "skip-back"; color: mini.hasSong ? Theme.cSub : Theme.cOff
    }
    MouseArea {
        x: 194; y: 0; width: 26; height: 30
        enabled: mini.hasSong
        onClicked: mini.prevClicked()
    }

    // 播放键（红色圆形 + 光晕）
    Rectangle {
        x: 225; y: 0; width: 32; height: 32; radius: 16
        color: "#26E0453C"
        visible: mini.hasSong
    }
    Rectangle {
        x: 228; y: 3; width: 26; height: 26; radius: 13
        color: mini.playing ? "#C7362E" : "#E0453C"
        gradient: Gradient {
            GradientStop { position: 0.0; color: mini.playing ? "#D8493F" : "#F05A50" }
            GradientStop { position: 1.0; color: "#C7362E" }
        }
        scale: playMouse.pressed ? 0.92 : 1.0
        Behavior on scale { NumberAnimation { duration: 80 } }
        AppIcon {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: mini.playing ? 0 : 1
            size: 11; name: mini.playing ? "pause" : "play"
            color: "#FFFFFF"; filled: true
        }
    }
    MouseArea {
        id: playMouse
        x: 222; y: 0; width: 38; height: 30
        enabled: mini.hasSong
        onClicked: mini.playPauseClicked()
    }

    // 下一首
    AppIcon {
        x: 260; y: 6; width: 18; height: 18; size: 18
        name: "skip-forward"; color: mini.hasSong ? Theme.cText : Theme.cOff
    }
    MouseArea {
        x: 254; y: 0; width: 34; height: 30
        enabled: mini.hasSong
        onClicked: mini.nextClicked()
    }

    // 队列
    AppIcon {
        x: 294; y: 7; width: 16; height: 16; size: 16
        name: "list"; color: Theme.cSub
    }
    MouseArea {
        x: 288; y: 0; width: 32; height: 30
        onClicked: mini.queueClicked()
    }
}
