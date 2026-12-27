# 旧版 Go 服务端（v1.x，仅参考）

自 **v2.0.0** 起，后端已迁入 C++ 插件进程（见 `src/api`、`src/app`、`src/core`），
本目录源码**不参与构建、打包或运行**，只保留下来便于对照 weapi 请求参数与旧接口行为。

- 旧的 `server` / `go_server/server_arm` 可执行文件已从仓库移除。
- `cookies.json`、`user_cache.json`、`/userdisk/Music/netease/` 等数据路径与旧版保持兼容。
