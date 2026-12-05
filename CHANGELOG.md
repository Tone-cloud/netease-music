# 更新记录

## v1.1.0（2026-12-05）

按 PenMods `doc/PLUGIN_DEV_GUIDE.md` 与参考插件 `penmods-qqmusic` 的规则做兼容性修复，
并修复了一批真机上可直接观察到的交互/播放问题。

### 播放（C++ 插件）

- **修正系统播放器 `PlayState` 枚举映射**。宿主 `YMediaPlayerManager::playState()` 的取值是
  `0=PLAYING, 1=PAUSED, 2=STOPPED`（见 PenMods `src/base/YEnum.h` 与 `doc/REVERSE_ENGINEERING.md`）。
  旧代码按 `0=STOPPED / 2=PLAYING` 处理，导致：
  - 播放开始后可能立刻调用 `onClickedPlay` 把歌暂停；
  - 轮询把「停止」当成「播放中」，永远检测不到播完，自动切歌失效。
  现在与 PenMods 的 `MusicPlayer::_play` 逻辑一致：只有不在播放时才补点击。
- `setHasLrc` / `closeRepeat` 改为每次播放都执行。旧代码把它们放在「未播放」分支里，
  当 `playAudio()` 已经直接开始播放时会跳过，歌词标记与关闭单曲循环失效。
- 播放实体改为 `delete entity`，让实体里的 `QString` / `QObject` 成员正常析构（对齐 PenMods）。
- **非 mp3 本地文件播放**：flac/m4a/wav/ogg 直接交给宿主会被当成未知格式。现在按 PenMods
  `MusicPlayer` 的做法，在 `/userdata/PenMods/netease-audiolinks/<hash>/` 下建 `<原名>.mp3`
  软链接再交给宿主；链接保留到进程结束，不删除正在播放的路径。
- 启动 server 时把 stdout/stderr 重定向到 `/tmp/netease-server.log`，方便 `adb shell` 排查。

### 播放（QML）

- **播完跳两首**：`main.qml` 与 `PlayerPage` 同时监听 `finished`，索引被推进两次。
  现在只由 `main.qml` 的 `handleTrackFinished()` 统一续播 —— 用户离开播放页去翻歌单也能连播。
  续播用 `Qt.callLater` 推迟到本轮 `finished` 分发之后，让 `PlayerPage` 先给上一首提交听歌记录，
  否则记录会被当成新歌的 0 秒播放丢掉。
- **点新歌却打开旧歌**：离开播放页时缓存了 `currentSong`，再次 `playSong()` 后
  `restorePageState("player")` 会把旧歌恢复回来。播放状态本来就在 root 全局属性上，
  已删除播放页的状态缓存。
- 从其它页面返回播放页时补一次状态提示（`Component.onCompleted`），不再是空白的「就绪」。
- 首页在 server 还没起来时首次请求推荐会失败，server 就绪后自动补拉一次。
- 已下载列表改为 server 就绪即加载，不再依赖登录态（未登录时点已下载的歌不会被误判为「未下载」）。

### 交互（QML）

- **本地音乐删除按钮点不到**：整行 `MouseArea` 声明在最后且默认 `z`，盖住了删除按钮与分组标题。
  改为 `z: -1`，删除按钮和分组展开恢复可点。
- **删除确认框按钮点不到**：全屏遮罩的 `MouseArea` 盖在确认卡片上。给卡片加 `z: 1`。
- 搜索结果 / 歌单歌曲行的整行 `MouseArea` 同样盖住了行内播放按钮，
  改为 `z: -1`，按钮的按压反馈恢复。
- 首页底部 Tab 用显式 `tabRow` id 取宽度，避免 `parent` 指向 Repeater 的歧义。
- 插件页每次打开都会 `pkill` 并重启 server，后台批量下载会被打断。
  现在先 `/ping`，只有连不上才启动 server。
- 插件目录从 `main.qml` 自身 URL 推导，不再硬编码 `com.netease.music`；
  安装目录改名后 server 仍能启动。
- 声明 `pluginName` 属性，消除插件管理器注入属性时的 QML 警告。
- 「我的」页在登录态晚于页面创建时不会加载数据。改为监听 `userInfo` 变化，
  按 uid 去重只请求一次。
- `ApiClient.clearSearchHistory` 改用 `baseUrl`，不再硬编码 `127.0.0.1:8002`。
- 修复 `root.transferStatusTimer.stop()` 的错误写法（`transferStatusTimer` 是 id，不是 root 属性）。

### 服务端（Go）

- **下载改为原子写入**：先写同目录临时文件，成功后 `rename` 到目标路径；
  失败/中断自动删除临时文件。旧实现断网时会留下半截 `.mp3`，
  而 `/download` 只检查文件是否存在，损坏的歌曲会被永久当成「已下载」。
- 下载失败时同步更新 `/transfer/status` 的错误信息。
- 修复登录页错误提示的字符串拼接（`"+(d.msg||...)+"` 被当成了字面量）。

### 构建与打包

- `package.ps1` 重写：
  - 不再硬编码 `C:\Users\aresi\Desktop\cc`，输出到仓库根目录的 `com.netease.music.zip`；
  - 自动查找 `server` / `go_server\server_arm` 与 `build\libnetease_player.so`；
  - 打包为带顶层目录 `com.netease.music/` 的 zip，与参考插件 `qqmusic_plugin.zip` 一致；
  - 缺少 `.so` 时给出明确提示（`-AllowMissingSo` 可只打 QML）。
- `build_server.ps1` 不再硬编码 Go 路径，构建后同步 `go_server\server_arm`。
- 新增 `build.sh`（Linux/WSL/CI），一键构建 server + 打包 zip，保留可执行位。
- GitHub Actions 现在同时编译 arm64 server 并产出可直接安装的
  `com.netease.music.zip`，不再只有 `.so` 产物。
- `.pro` 去掉未使用的 `-lGLESv2 -lEGL -lmali`，避免在缺少这些库的固件上加载失败。
- `metadata.json`：`version` 改为语义化版本 `1.1.0`，`author` 改为仓库作者。

### 兼容性说明

- `metadata.json` 的 `icon` 保持绝对 `file://` 路径：当前 PenMods 的
  `YImage.imageName` 只认 `qrc:/` 与 `file:/` 前缀（见 `qml/commons/YImage.qml`），
  文档里写的相对路径会被拼成 `image://icons/icon.png.png` 而无法显示。
- 插件仍通过 `qmlRegisterType` 注册 `NeteasePlayer`（指南允许的 `attach_engine` 用法），
  未改成 context property；两种方式在插件被运行时禁用/卸载时都有同样的生命周期限制。
