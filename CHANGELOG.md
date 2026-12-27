# v2.1.0

参考 [BiliPocket v2.0.0](https://github.com/Haikure/BiliPocket/releases/tag/v2.0.0) 重构：
后端进入插件进程、320×170 单屏适配、瘦身安装包；并新增插件内扫码 / 短信登录。只适配 320×170 单屏。
v1.x 的修复记录见 `网易云插件界面优化说明.md`。

## 架构：后端迁入 C++ 插件进程

- 不再需要外部 Go `server` 进程。接口请求、登录、下载、缓存、搜索历史全部由
  `libnetease_player.so` 内的 C++ 后端完成（`src/app`、`src/api`、`src/core`）。
- **weapi 加密用纯 C++ 重写**（AES-128-CBC 双层 + RSA 模幂，`src/core/Crypto.cpp`），
  eapi 使用 AES-128-ECB；两者均与旧 Go 实现输出逐字节一致，CI 构建前在宿主跑
  `tests/crypto_test.cpp` 对照向量。
- QML 的 `ApiClient` 由 QML singleton 改为 `attach_engine()` 注入的 C++ 对象
  （`rootContext()->setContextProperty("ApiClient", api)`），各页面调用方式不用改。
- `init_plugin()` 注册 `NeteasePlayer` 类型；`attach_engine()` 在 GUI 线程创建后端；
  `destroy_plugin()` 取消请求并停止登录页服务。
- 浏览器登录页（8667 端口）保留为备用，改为插件内的 `QTcpServer` 迷你 HTTP 服务。
- 下载使用 `QNetworkAccessManager` 异步写临时文件 + `rename` 原子落盘；批量下载队列语义不变。
- 数据完全兼容：`cookies.json`、`user_cache.json` 仍在插件目录；
  歌曲/歌词/元数据仍在 `/userdisk/Music/netease/`。
- 移除 `plugin/` 旧目录、`AudioDecoder`、预编译 `go_server/server_arm`；
  `go_server/` 仅保留源码作参考。
- 安装包只剩 `libnetease_player.so + qml/ + metadata.json + icon.png`。

## 新增：插件内扫码 + 短信登录

- 新增 `qml/pages/LoginPage.qml`（320×170）：顶部切换「扫码登录 / 短信登录」。
  「我的」页未登录时新增「扫码 / 短信登录」按钮，点击进入。
- **扫码登录**：
  - 先调用 `POST /weapi/register/anonimous` 做匿名设备注册换取 `MUSIC_A`
    （用户名 = base64(deviceId + " " + base64(md5(deviceId XOR 固定key)))），
    随机 deviceId 被拒（code 400）时自动换新 deviceId 重试，最多 5 次。
  - 通过 **eapi**（`/eapi/login/qrcode/unikey`、`/eapi/login/qrcode/client/login`，
    `type=3`，AES-128-ECB）获取 `unikey` 并轮询；失败时回退桌面 UA 明文
    `/api/login/qrcode/unikey` + `/api/login/qrcode/client/login`。
  - 二维码内容 `https://music.163.com/login?codekey=<unikey>` 由内置
    [Nayuki qrcodegen](https://github.com/nayuki/QR-Code-generator)（MIT）在本地生成
    111px 24 位 BMP，QML Image 直接显示，不依赖网络图片或 Canvas。
  - 轮询状态：801 等待扫码 / 802 已扫码待确认 / 803 登录成功 / 800 已过期；
    登录成功自动吸收 cookie（Set-Cookie 与响应体 `cookie` 字段）、写 `cookies.json`、
    关闭离线模式并刷新登录态。
- **短信登录**：
  - `POST /weapi/sms/captcha/sent`（`cellphone`、`ctcode=86`）发送验证码，UI 60 秒倒计时；
  - `POST /weapi/w/login/cellphone`（`phone`、`countrycode=86`、`captcha`、`rememberLogin`）
    提交验证码登录；同样先确保 `MUSIC_A` 就绪，登录成功吸收 cookie 并保存。
  - 手机号 / 验证码输入复用宿主虚拟键盘 `VirtualKeyboardInput`（2 代 `YInputPage`）。
  - 接口失败（如 -462 风控、503 验证码错误）会展示服务端 message / blockText。
- 设备指纹：首次启动生成并持久化 `deviceId/os/osver/appver/channel/WNMCID/_ntes_nnid/WEVNSM`；
  登出只清登录态，保留设备指纹与 `MUSIC_A`，避免下次登录被风控。

## 屏幕与视觉

- 仅适配 320×170（2 代词典笔），移除双屏缩放逻辑：`main.qml` 固定 320×170，
  `Theme.qml` 固定 1:1 尺寸；`Theme.px()/py()/sp()` 保留为兼容调用。
- 新深色中性配色 + 网易云红品牌色；列表/卡片/弹窗/按钮颜色统一由 `Theme` 令牌控制。
- 移除内置 `msyh.ttf`（15MB）：字体使用宿主 `qmlGlobal.fontFamily`，回退 `sans-serif`。

## 构建与发布

- qmake 工程位于仓库根目录 `netease.pro`，源码按 `src/{plugin,core,api,app,player}` 分层。
- GitHub Actions：先跑宿主 crypto 回归（含 eapi AES-ECB 与匿名注册用户名向量），
  再交叉编译 `.so`、校验 AArch64 与 `init_plugin/attach_engine/destroy_plugin` 导出、
  确认未链接 mali/EGL/GLES，最后打包上传 `com.netease.music.zip`（不含 server、不含字体）。
- 打 `v*` tag 自动用 `CHANGELOG.md` 创建 GitHub Release。
- `metadata.json` 版本 **2.0.0**。
