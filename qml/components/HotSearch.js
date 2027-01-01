.pragma library

// 热门搜索兜底数据源（接口未返回或离线时使用）。
// 需要调整默认热词时只改这里；正常在线时搜索页会优先展示 ApiClient.searchHot 的实时热词。
// 每项为搜索关键词字符串，最多取前 10 个展示。
var KEYWORDS = [
    "周杰伦",
    "晴天",
    "林俊杰",
    "陈奕迅",
    "薛之谦",
    "稻香",
    "起风了",
    "孤勇者",
    "邓紫棋",
    "毛不易"
]

function keywords() {
    return KEYWORDS.slice(0, 10)
}
