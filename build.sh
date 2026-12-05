#!/usr/bin/env bash
# 一键构建 + 打包（Linux / WSL / GitHub Actions）
# 产物: com.netease.music.zip（可直接解压到 /userdisk/PenMods/plugins/）
#
# 说明：libnetease_player.so 依赖词典笔专用 aarch64 Qt，无法在本脚本里本地编译；
# 请先用 GitHub Actions（.github/workflows/build.yml）产出 .so，放到 build/ 下。
set -euo pipefail
cd "$(dirname "$0")"

echo "[1/3] build Go server (linux/arm64)"
if command -v go >/dev/null 2>&1; then
  (cd go_server && CGO_ENABLED=0 GOOS=linux GOARCH=arm64 \
    go build -trimpath -ldflags "-s -w" -o ../server .)
else
  echo "  go not found, fallback to go_server/server_arm"
fi

if [ ! -f server ] && [ ! -f go_server/server_arm ]; then
  echo "ERROR: no server binary (install Go or commit go_server/server_arm)" >&2
  exit 1
fi

SO=""
for candidate in build/libnetease_player.so plugin/build/libnetease_player.so libnetease_player.so; do
  if [ -f "$candidate" ]; then SO="$candidate"; break; fi
done
if [ -z "$SO" ]; then
  echo "ERROR: libnetease_player.so not found." >&2
  echo "       Download it from the GitHub Actions artifact into build/." >&2
  exit 1
fi

echo "[2/3] stage com.netease.music/"
rm -rf build/package
mkdir -p build/package/com.netease.music
cp metadata.json icon.png build/package/com.netease.music/
if [ -f server ]; then
  cp server build/package/com.netease.music/server
else
  cp go_server/server_arm build/package/com.netease.music/server
fi
cp "$SO" build/package/com.netease.music/libnetease_player.so
cp -r qml build/package/com.netease.music/qml

echo "[3/3] zip"
python3 - <<'PY'
import os, stat, zipfile
root = "build/package"
out = "com.netease.music.zip"
exec_files = {"server", "libnetease_player.so"}
if os.path.exists(out):
    os.remove(out)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for dp, dns, fns in os.walk(root):
        dns.sort(); fns.sort()
        for fn in fns:
            full = os.path.join(dp, fn)
            arc = os.path.relpath(full, root).replace(os.sep, "/")
            zi = zipfile.ZipInfo.from_file(full, arc)
            zi.external_attr = (stat.S_IFREG | (0o755 if fn in exec_files else 0o644)) << 16
            zi.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(zi, open(full, "rb").read())
print("packaged", out, os.path.getsize(out), "bytes")
PY

echo "done: com.netease.music.zip"
