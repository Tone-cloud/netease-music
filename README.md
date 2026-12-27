# 网易云音乐 - 词典笔插件 v2.0.0

为有道词典笔 2 代（YDP02X，`320×170`，PenMods 框架）开发的网易云音乐第三方客户端。

> v2.0.0 按 BiliPocket v2.0.0 的思路重构：**后端整体迁入 C++ 插件进程内运行**，
> 不再需要外部 Go `server` 进程；不再内置 15MB 字体文件；只适配 320×170 单屏。

## 架构

```
┌─────────────────────────────────────────────┐
│                qml/ (QtQuick 2.12)           │
│  首页 / 搜索 / 歌单 / 播放器 / 个人中心 / 本地   │
├─────────────────────────────────────────────┤
│  libnetease_player.so（单文件，插件进程内）      │
│  ├─ NeteaseApi (QML 的 ApiClient)             │
│  │   ├─ NeteaseWeapi  weapi 加密 / CookieJar   │
│  │   ├─ NeteaseDownloads  下载 / 批量队列       │
│  │   ├─ LocalLibrary  本地音乐 / 搜索历史       │
│  │   ├─ NeteaseOfflineStore 离线缓存            │
│  │   └─ NeteaseLoginServer  :8667 浏览器登录页  │
│  └─ NeteasePlayer  桥接宿主系统播放器 + 状态轮询  │
├─────────────────────────────────────────────┤
│ QNetworkAccessManager ──HTTPS──▶ music.163.com│
│ 宿主系统播放器（播放 /userdisk/Music/netease）   │
└─────────────────────────────────────────────┘
```

- **没有外部进程**：接口请求、登录、下载、缓存、搜索历史全部在插件 .so 内完成。
- 下载先写临时文件再 `rename`，失败不留半截文件；播放仍交给宿主系统播放器（含 `.lrc` 歌词）。
- 旧的 `go_server/` 只保留作参考实现，不参与构建、打包和运行。

## 功能

- ✅ **扫码登录**：插件内直接显示二维码，手机网易云音乐 App 扫一扫并确认
- ✅ **短信登录**：手机号 + 短信验证码（未注册手机号验证后自动注册）
- ✅ 浏览器备用登录：`http://词典笔IP:8667/verify.html` 粘贴 `MUSIC_U`
- ✅ 搜索歌曲 / 歌手，搜索历史（最多 20 条，持久化）
- ✅ 推荐歌单 / 每日推荐 / 排行榜 / 私人 FM
- ✅ 歌单详情 / 播放全部 / 批量下载
- ✅ 下载（含同名 `.lrc`）、缓存列表、本地音乐分组浏览 / 删除
- ✅ 播放结束自动续播下一首已下载歌曲（离开播放页也生效）
- ✅ 离线模式（缓存登录态 / 歌单 / 用户信息 / 等级）、未登录也能播本地已下载歌曲
- ✅ 固定 320×170 布局（2 代词典笔）

## 安装

1. 从 GitHub Actions 的 `com.netease.music` 产物（或 Releases）下载 `com.netease.music.zip`。
2. 解压到 `/userdisk/PenMods/plugins/`，得到：

```text
/userdisk/PenMods/plugins/com.netease.music/
├── libnetease_player.so
├── metadata.json
├── icon.png
└── qml/
    ├── main.qml
    ├── components/
    └── pages/
```

3. 在 PenMods 插件管理中启用「网易云音乐」，重启词典笔。
4. 从 v1.x 升级：保留原目录里的 `cookies.json`、`user_cache.json`，
   覆盖其余文件；旧的 `server` 可执行文件可以删除（v2.0.0 不再使用）。

> `cookies.json` / `user_cache.json` 保存在插件目录；歌曲在 `/userdisk/Music/netease/`，
> 与旧版完全兼容，升级不丢登录与已下载歌曲。

## 登录

在「我的」页点击 **扫码 / 短信登录**，进入插件内登录页（顶部可切换两种方式）：

- **扫码登录**：默认方式。插件调用 eapi 接口获取 `unikey`（必要时先用 `register/anonimous`
  做匿名设备注册拿 `MUSIC_A`，规避 -462 风控），本地生成 111px 二维码显示在 320×170 屏幕上。
  用网易云音乐 App 扫码并在手机上确认后自动登录；二维码过期或被风控时点「刷新二维码」。
  轮询状态：`801` 等待扫码、`802` 已扫码待确认、`803` 登录成功、`800` 已过期。
- **短信登录**：切到「短信登录」标签，点击手机号输入框（调用宿主虚拟键盘），输入 11 位手机号，
  点「发送验证码」；收到短信后输入 4-6 位验证码并点「登录」。
- **浏览器备用**：电脑访问 `http://词典笔IP:8667/verify.html` 粘贴 `MUSIC_U`（保留旧方式）。

登录页服务跑在插件进程内（`QTcpServer`），只监听 8667 端口；主接口不再暴露任何本地 HTTP 端口。

## 屏幕与主题

- 固定 320×170（YDP02X），不做双屏缩放；`Theme.px()/py()/sp()` 均为 1:1。
- 不再加载 `msyh.ttf`，字体使用宿主 `qmlGlobal.fontFamily`，缺失时回退 `sans-serif`。
- 新增登录页 `qml/pages/LoginPage.qml`：左侧二维码白底卡片 119×119，右侧状态与刷新按钮；
  短信页三个输入/按钮行 + 状态行，全部在 320×170 内显示。

## 编译

依赖：
- Qt 5.15.2 for aarch64（词典笔专用，`Lyrecoul/qt-5.15.2-for-aarch64-dictpen-linux`）
- `aarch64-dictpen-linux-gnu-gcc` 工具链
- C++17（qmake 工程：根目录 `netease.pro`）

```bash
qmake netease.pro
make -j$(nproc)          # 产出 build/libnetease_player.so
./build.sh               # 打包 com.netease.music.zip
```

推送代码到 `main` 后 GitHub Actions 会：
1. 先在宿主上编译运行 `tests/crypto_test.cpp`（weapi AES/RSA 与旧 Go 实现逐字节对照）
2. 交叉编译 `build/libnetease_player.so`（验证 AArch64 与导出符号 `init_plugin/attach_engine/destroy_plugin`）
3. 打包并上传 `com.netease.music.zip`

Windows 下可用 `pwsh -File .\package.ps1` 打包（需要 `build\libnetease_player.so`）。

## 故障排查

- 插件日志：`adb logcat | grep -E 'NeteasePlugin|NeteaseApi|weapi|login|download'`
- 浏览器登录页打不开：确认 8667 未被占用；插件加载后 `[login] browser login page ...` 日志会出现
- 无法播放：先下载歌曲；部分歌曲需要 VIP
- 播完自动切歌异常：检查日志里的 `[NeteasePlayer] ... playState=`（宿主枚举 `0=PLAYING 1=PAUSED 2=STOPPED`）
- 下载失败：查看 `[batch]` / `[download]` 日志与 `/userdisk/Music/netease/` 下是否有残留 `.part-*`

## 数据目录

| 路径 | 内容 |
|------|------|
| `/userdisk/Music/netease/` | 下载的歌曲、同名 `.lrc` 与 `.json` 元数据 |
| `/userdisk/Music/netease/<歌单名>/` | 歌单批量下载的歌曲 |
| `/userdisk/Music/netease/cache/` | 缓存目录（7 天自动清理） |
| `/userdisk/Music/netease/search_history.json` | 搜索历史 |
| `<插件目录>/cookies.json` | 登录 Cookie（MUSIC_U 等） |
| `<插件目录>/user_cache.json` | 离线缓存与离线模式开关 |
| `/userdata/PenMods/netease-audiolinks/` | 非 mp3 文件交给系统播放器的临时 `.mp3` 软链接 |

## 更新记录

见 [CHANGELOG.md](CHANGELOG.md)（v1.x 的历史记录在 `网易云插件界面优化说明.md`）。

## License

GPL-3.0
