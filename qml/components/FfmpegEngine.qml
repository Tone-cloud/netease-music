import QtQuick 2.12
import FFmpegPlayer 1.0 as FP

// 常驻内嵌音频引擎（PenMods FFmpegPlayer QML 模块）。
// 由插件 C++ 在 attach_engine 时创建（不属于任何页面），插件页面销毁时由 main.qml 主动停止；
// 设备未部署 FFmpegPlayer 时本组件不会被加载，QML 自动回退宿主系统播放器。
// 只播音频：不显示界面、不渲染视频帧。
Item {
    id: engine
    visible: false
    opacity: 0.0
    width: 1
    height: 1

    // 当前播放的本地文件路径（赋值即触发 sourceChanged，与 NeteasePlayer 接口一致）
    property string source: ""
    readonly property bool ready: true

    signal finished()
    signal errorOccurred(string message)
    // 播放进度（约 250ms 一次）与时长（毫秒），用于歌词与界面按真实进度同步
    signal positionChanged(real ms)
    signal durationChanged(real ms)
    // 引擎真实播放状态：0=Stopped 1=Playing 2=Paused 3=Loading
    // （重新播放同一路径时 source 属性不变，必须靠该信号把状态重新同步给页面与系统面板）
    signal playbackStateChanged(int state)

    function toUrl(p) {
        var s = String(p || "")
        if (s.indexOf("file://") === 0) return s
        return "file://" + encodeURI(s)
    }

    function play(path) {
        var p = String(path || "")
        if (p === "") return
        source = p
        vp.open(toUrl(p), "", ({}))
    }

    function stop() {
        vp.stop()
        source = ""
    }

    function pause() { vp.pause() }

    // FFmpegPlayer.VideoPlayer.PlaybackState: 0=Stopped 1=Playing 2=Paused 3=Loading
    function resume() {
        var st = vp.playbackState
        if (st === 2 || st === 0) vp.play()
    }

    function togglePause() {
        if (vp.playbackState === 1) vp.pause()
        else vp.play()
    }

    // 与 NeteasePlayer.hostPlayState 一致：0=播放中 1=暂停 2=停止
    function hostPlayState() {
        var st = vp.playbackState
        if (st === 1) return 0
        if (st === 2) return 1
        if (st === 0) return 2
        return 0 // 3=Loading 视作播放中
    }

    function positionMs() {
        return Math.max(0, Math.round((vp.position || 0) * 1000))
    }

    function durationMs() {
        var d = vp.duration || 0
        return d > 0 ? Math.round(d * 1000) : 0
    }

    function seekTo(ms) {
        vp.seek(Math.max(0, Number(ms) || 0) / 1000)
        return true
    }

    function errorString() { return vp.errorString || "" }

    // 供低频兜底轮询读取的原始状态（见 playbackStateChanged）
    function rawPlaybackState() { return Number(vp.playbackState) }

    FP.VideoPlayer {
        id: vp
        width: 1
        height: 1
        visible: false
        autoPlay: false
        progressBarEnabled: false
        onEndOfMedia: engine.finished()
        onPlaybackStateChanged: engine.playbackStateChanged(Number(vp.playbackState))
        onPositionChanged: {
            var p = Number(vp.position)
            if (!isFinite(p) || p < 0) p = 0
            engine.positionChanged(Math.round(p * 1000))
        }
        onDurationChanged: {
            var d = Number(vp.duration)
            if (!isFinite(d) || d < 0) d = 0
            engine.durationChanged(Math.round(d * 1000))
        }
        onErrorOccurred: function(msg) {
            console.log("[FfmpegEngine] error:", msg)
            engine.errorOccurred(String(msg || "播放错误"))
        }
    }
}
