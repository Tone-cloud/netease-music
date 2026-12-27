# 网易云音乐 · 词典笔插件

为有道词典笔 2 代（YDP02X，320×170，PenMods 框架）打造的网易云音乐客户端。
网易云红品牌视觉、单文件插件、开箱即用：登录、推荐、歌单、搜索、歌词同步、下载与离线缓存全部内置。

## 功能亮点

- **扫码登录**：插件内直接显示二维码，用手机网易云音乐 App「扫一扫」并确认，自动登录。
- **短信登录**：手机号 + 短信验证码登录，支持倒计时重发，未注册手机号验证后自动注册。
- **发现音乐**：每日推荐、推荐歌单、排行榜、私人 FM。
- **搜索**：歌曲搜索、热门搜索、搜索历史。
- **我的音乐**：个人中心、等级/会员标识、我的歌单、最近播放、离线模式。
- **播放页**：网易云风格旋转唱片 + 封面 + 实时歌词 + 进度条 + 播放/暂停、上一首/下一首、下载、播放队列。
- **插件队列**：播放顺序完全由插件歌单列表控制，自动续播下一首已下载歌曲；支持队列弹层点选。
- **下载与本地**：单曲/歌单批量下载（音频 + 同名 `.lrc`），本地音乐按歌单目录分组浏览、删除。
- **轻量**：后端运行在插件进程内，无外部服务；安装包约 300 KB。

## 安装

1. 下载 `com.netease.music.zip`。
2. 解压到 `/userdisk/PenMods/plugins/`：

```text
/userdisk/PenMods/plugins/com.netease.music/
├── libnetease_player.so
├── metadata.json
├── icon.png
└── qml/
```

3. 在 PenMods 插件管理中启用「网易云音乐」，重启词典笔。
4. 打开插件即可使用。

升级时保留插件目录中的 `cookies.json`、`user_cache.json` 与 `watch_device_id`，覆盖其余文件即可保留登录态和离线缓存；已下载歌曲在 `/userdisk/Music/netease/`，不受升级影响。

## 登录说明

在「我的」页面点击 **立即登录 / 注册**，进入登录页（顶部可切换方式）：

- **扫码登录**：默认方式。二维码有效期约 3 分钟；过期或提示风控时点「刷新二维码」。
- **短信登录**：切到「短信登录」，点击输入框调出键盘，输入 11 位手机号和收到的验证码，点「登录」。
- 短信发送与登录走穿戴端网关，不触发 PC 端 `-462` 人机验证；若提示号码不规范、发送过频或验证码错误，按提示重试即可。

> 登录信息仅保存在词典笔本地（插件目录 `cookies.json`），不会上传到第三方。

## 使用说明

- **播放**：在歌单/搜索结果中点击歌曲即按当前列表顺序播放；未下载的歌曲会提示先下载。
- **播放队列**：播放页 / 歌曲列表只播放已下载歌曲，自动跳过未下载；上一首/下一首与自动续播均按插件歌单顺序。
- **下载**：播放页点「↓ 下载」下载当前歌曲（含歌词）；歌单页点「↓」批量下载整个歌单。
- **本地音乐**：首页或「我的」进入「本地音乐」，按目录分组，点击分组展开，点击歌曲按其所在文件夹列表顺序播放。
- **离线模式**：「我的」页可开启，断网时使用缓存数据。

## 数据目录

| 路径 | 内容 |
|---|---|
| `/userdisk/Music/netease/` | 下载的歌曲、同名 `.lrc` 与 `.json` 元数据 |
| `/userdisk/Music/netease/<歌单名>/` | 歌单批量下载的歌曲 |
| `/userdisk/Music/netease/cache/` | 缓存目录（自动清理过期缓存） |
| `/userdisk/Music/netease/search_history.json` | 搜索历史 |
| `<插件目录>/cookies.json` | 登录 Cookie |
| `<插件目录>/user_cache.json` | 离线缓存与离线模式开关 |
| `<插件目录>/watch_device_id` | 短信登录网关设备标识 |
| `/userdata/PenMods/netease-audiolinks/` | 非 mp3 歌曲的临时 `.mp3` 链接 |

## 常见问题

- **二维码不显示 / 登录失败**：确认插件已启用并重启过词典笔；查看日志中的 `[login]`、`[identity]` 输出。
- **短信收不到**：确认手机号输入正确、网络正常；60 秒后可重发，避免短时间内频繁发送。
- **歌曲无法播放**：先下载再播放；部分歌曲需要网易云会员权限。
- **播放不按列表**：确认播放页右上角「队列」中的顺序；上一首/下一首会自动跳过未下载歌曲。
- **下载失败**：检查网络与存储空间；日志中搜索 `[download]`、`[batch]`。
- **查看日志**：`adb logcat | grep -E 'NeteasePlugin|NeteaseApi|login|identity|wearable|weapi|eapi'`。

## 从源码构建

依赖：Qt 5.15.2 for aarch64（词典笔专用 SDK）、`aarch64-dictpen-linux-gnu-g++`、C++17。

```bash
qmake netease.pro
make -j$(nproc)   # 产出 build/libnetease_player.so
./build.sh        # 打包 com.netease.music.zip
```

Windows 下可用 `pwsh -File .\package.ps1` 打包（需先把 `libnetease_player.so` 放到 `build\`）。

推送 `v*` 标签会自动构建并发布 GitHub Release。

## 第三方组件

- [Nayuki QR Code generator](https://github.com/nayuki/QR-Code-generator)（MIT License）——用于本地渲染登录二维码。

## License

GPL-3.0
