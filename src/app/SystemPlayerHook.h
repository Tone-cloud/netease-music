#pragma once

// 系统播放页「上一曲 / 下一曲 / 曲末」接管：
// 当宿主正在播放的文件位于网易云音乐下载目录（或插件生成的临时软链接）时，
// 按已下载歌曲列表顺序切歌，不走宿主自身播放列表；其他来源一律交还宿主/PenMods。
void neteaseInstallSystemPlayerHook(void *hookApi);
