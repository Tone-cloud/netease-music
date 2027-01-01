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

// ── 音质档位 ──
var LEVELS = ["standard", "higher", "exhigh", "lossless", "hires", "jyeffect", "sky", "jymaster"]

function normalizeLevel(level) {
    var l = String(level || "").trim().toLowerCase()
    if (LEVELS.indexOf(l) >= 0) return l
    if (l === "flac" || l === "sq") return "lossless"
    if (l === "hi-res" || l === "hi_res") return "hires"
    if (l === "master") return "jyeffect"
    return "standard"
}

function isLosslessLevel(level) {
    var l = normalizeLevel(level)
    return l === "lossless" || l === "hires" || l === "jyeffect" || l === "sky" || l === "jymaster"
}

function levelRank(level) {
    switch (normalizeLevel(level)) {
    case "standard": return 1
    case "higher": return 2
    case "exhigh": return 3
    case "lossless": return 4
    case "hires": return 5
    case "jyeffect": return 6
    case "sky": return 6
    case "jymaster": return 7
    }
    return 0
}

function levelLabel(level) {
    switch (String(level || "")) {
    case "higher": return "较高 192k"
    case "exhigh": return "极高 320k"
    case "lossless": return "无损 FLAC"
    case "hires": return "Hi-Res"
    case "jyeffect": return "超清母带"
    case "sky": return "沉浸声"
    case "jymaster": return "超清母带"
    case "standard": return "标准 128k"
    }
    return "标准 128k"
}

// 列表徽标用短标签；未知音质返回空串
function levelShort(level) {
    switch (String(level || "")) {
    case "standard": return "128K"
    case "higher": return "192K"
    case "exhigh": return "320K"
    case "lossless": return "FLAC"
    case "hires": return "Hi-Res"
    case "jyeffect": return "母带"
    case "sky": return "沉浸声"
    case "jymaster": return "大师"
    }
    return ""
}

// 实时网速：bytes/s → "1.2 MB/s" / "328 KB/s"
function speed(bytes) {
    var v = Number(bytes || 0)
    if (!(v > 0)) return ""
    if (v >= 1048576) return (v / 1048576).toFixed(1) + " MB/s"
    if (v >= 1024) return Math.round(v / 1024) + " KB/s"
    return Math.round(v) + " B/s"
}

// 歌词元数据行（作词 / 作曲 / 编曲 / 制作人等）不进入歌词滚动展示
var LYRIC_META_RE = /^\s*(作词|作曲|编曲|作词人|作曲人|词|曲|编|制作人|producer|lyricist|composer|arranger|op|sp|混音|母带|录音|和声|吉他|贝斯|鼓|弦乐|出品|发行|监制|统筹|策划|营销|音乐出品|录音师|混音师|母带工程师|人声|配唱|弦乐编写|制作统筹|词曲|音乐制作|编曲制作|特别鸣谢)\s*[:：]/i

function isLyricMeta(text) {
    return LYRIC_META_RE.test(String(text || ""))
}
