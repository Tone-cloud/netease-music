# v2.0.0

参考 [BiliPocket v2.0.0](https://github.com/Haikure/BiliPocket/releases/tag/v2.0.0) 重构：
后端进入插件进程、双屏自适应、瘦身安装包。v1.x 的修复记录见 `网易云插件界面优化说明.md`。

## 架构：后端迁入 C++ 插件进程

- 不再需要外部 Go `server` 进程。接口请求、登录、下载、缓存、搜索历史全部由
  `libnetease_player.so` 内的 C++ 后端完成（`src/app`、`src/api`、`src/core`）。
- **weapi 加密用纯 C++ 重写**（AES-128-CBC 双层 + RSA 模幂，`src/core/Crypto.cpp`），
  与旧 Go 实现的输出逐字节一致；CI 每次构建前在宿主上跑 `tests/crypto_test.cpp` 对照向量。
- QML 的 `ApiClient` 由 QML singleton 改为 `attach_engine()` 注入的 C++ 对象
  （`engine->rootContext()->setContextProperty("ApiClient", api)`），方法名、参数与回调形状
  与旧版一致，各页面调用不用改。
- `init_plugin()` 注册 `NeteasePlayer` 类型；`attach_engine()` 在 GUI 线程创建后端，
  网络对象全部在事件循环里创建/使用；`destroy_plugin()` 取消请求并停止登录页服务。
- 浏览器登录页（8667 端口）改为插件内的 `QTcpServer` 迷你 HTTP 服务，用法不变。
- 下载使用 `QNetworkAccessManager` 异步写临时文件 + `rename` 原子落盘；批量下载队列、
  暂停/取消语义与旧版一致。
- 数据完全兼容：`cookies.json`、`user_cache.json` 仍在插件目录；
  歌曲/歌词/元数据仍在 `/userdisk/Music/netease/`。
- `plugin/` 旧目录、`AudioDecoder`（早已不用的内置解码器）、`go_server/server_arm`
  预编译二进制已移除；`go_server/` 仅保留源码作参考，不参与构建/打包。
- 安装包只剩 `libnetease_player.so + qml/ + metadata.json + icon.png`，
  从 v1.x 升级后可删除旧目录里的 `server`。

## 双屏适配（320×170 / 800×254）

- `qml/main.qml` 按根容器实际宽高同步 `Theme.screenW / screenH / s = 高度 / 170`。
- `Theme.qml` 改为 BiliPocket 式的令牌体系：`designW/designH`、`wide`、`sv`、
  `contentW/readableW`、`px()/py()/sp()`，所有尺寸/间距/字号经令牌缩放。
- 全部页面里的硬编码像素值改为 `Theme.px()/Theme.sp()`；320×170 下 `s=1`，保持像素级一致。
- 800×254 下按高度放大、横向自然得到更多内容宽度；字体、按钮、热区同步放大。
- 移除内置 `msyh.ttf`（15MB）：字体使用宿主 `qmlGlobal.fontFamily`，回退 `sans-serif`。

## 视觉

- 新深色中性配色（BiliPocket 系列风格）+ 网易云红品牌色；统一圆角/间距 token。
- 列表/卡片/弹窗/按钮颜色统一由 `Theme` 令牌控制。

## 构建与发布

- qmake 工程移至仓库根目录 `netease.pro`，源码按
  `src/{plugin,core,api,app,player}` 分层（参考 BiliPocket 的目录约定）。
- GitHub Actions：先跑宿主 crypto 回归，再交叉编译 `.so`、校验 AArch64 与
  `init_plugin/attach_engine/destroy_plugin` 导出、确认未链接 mali/EGL/GLES，
  最后打包并上传 `com.netease.music.zip`（不含 server、不含字体）。
- 打 `v*` tag 时会自动用 `CHANGELOG.md` 作为说明创建 GitHub Release（需仓库权限）。
- `package.ps1` / `build.sh` 改为只打包单 `.so` 方案。
- `metadata.json` 版本 **2.0.0**。
