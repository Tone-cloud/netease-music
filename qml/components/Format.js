.pragma library

// 页面共用的纯函数（数字/时间格式化、网易云 track 解析）。

function trimZero(s) {
    if (s.length > 2 && s.charAt(s.length - 1) === "0" && s.charAt(s.length - 2) === ".")
        return s.substring(0, s.length - 2)
    return s
}

// 计数格式化：1.2万 / 1.2亿；<=0 返回 zeroText（如 "赞"、"评论" 或 ""）
function count(n, zeroText) {
    var v = Number(n || 0)
    if (!(v > 0)) return zeroText === undefined ? "" : zeroText
    if (v >= 100000000) return trimZero((v / 100000000).toFixed(1)) + "亿"
    if (v >= 10000) return trimZero((v / 10000).toFixed(1)) + "万"
    return String(Math.floor(v))
}

// 毫秒 → mm:ss
function clock(ms) {
    if (!ms || ms < 0) return "00:00"
    var total = Math.floor(ms / 1000)
    var m = Math.floor(total / 60)
    var s = total % 60
    return (m < 10 ? "0" + m : "" + m) + ":" + (s < 10 ? "0" + s : "" + s)
}

// 秒级时间戳 → 刚刚 / n 分钟前 / n 小时前 / n 天前 / M-D
function relativeTime(ts) {
    var t = Number(ts || 0)
    if (t <= 0) return ""
    var diff = Date.now() - t
    if (diff < 0) diff = 0
    var min = Math.floor(diff / 60000)
    if (min < 1) return "刚刚"
    if (min < 60) return min + "分钟前"
    var hr = Math.floor(min / 60)
    if (hr < 24) return hr + "小时前"
    var day = Math.floor(hr / 24)
    if (day < 7) return day + "天前"
    var d = new Date(t)
    return (d.getMonth() + 1) + "-" + d.getDate()
}

// 网易云 track → 插件歌曲对象（兼容 ar/al 与 artists/album 两种结构）
function parseSong(s) {
    if (!s) return null
    var artistList = s.ar || s.artists || []
    var names = []
    for (var i = 0; i < artistList.length; ++i) {
        if (artistList[i] && artistList[i].name) names.push(artistList[i].name)
    }
    var al = s.al || s.album || {}
    return {
        id: s.id,
        name: s.name || "未知歌曲",
        artist: names.join(" / ") || "未知歌手",
        album: al.name || "",
        cover: al.picUrl || al.pic || "",
        duration: s.dt || s.duration || 0,
        vip: s.fee === 1 || s.fee === 4,
        sq: !!(s.sq || s.h || s.high),
        localPath: ""
    }
}

function parseSongs(tracks, limit) {
    var out = []
    if (!tracks) return out
    var n = Math.min(tracks.length, limit || 100)
    for (var i = 0; i < n; ++i) {
        var song = parseSong(tracks[i])
        if (song) out.push(song)
    }
    return out
}

// 字幕/评论等 HTML 富文本转义
function escapeHtml(s) {
    return String(s === undefined || s === null ? "" : s)
        .replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
}
