.pragma library

// 网易云 CDN 图片尺寸处理：封面/头像统一走 ?param=WxH 服务端缩略图，
// 避免为 30-50px 的小控件下载整张原图（列表加载卡顿的主要来源）。

function isPassthrough(s) {
    if (!s) return true
    return s.indexOf("data:") === 0 || s.indexOf("image://") === 0
        || s.indexOf("file:") === 0 || s.indexOf("qrc:") === 0 || s.charAt(0) === "/"
}

function cleanBase(url) {
    var s = String(url || "").trim()
    if (!s) return ""
    if (isPassthrough(s)) return s
    var q = s.indexOf("?")
    if (q >= 0) s = s.slice(0, q)
    var h = s.indexOf("#")
    if (h >= 0) s = s.slice(0, h)
    return s
}

// 与显示尺寸 2x 的缩略图（目标像素小于 32 时按 32 取，避免过糊）
function sized(url, w, h) {
    var s = String(url || "").trim()
    if (!s) return ""
    if (isPassthrough(s)) return s
    var base = cleanBase(s)
    if (base.indexOf("http://") !== 0 && base.indexOf("https://") !== 0) return s
    var ww = Math.max(32, Math.round(w || 64))
    var hh = Math.max(32, Math.round(h || 64))
    return base + "?param=" + ww + "y" + hh
}
