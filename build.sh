#!/usr/bin/env bash
# 构建 + 打包（Linux / WSL / GitHub Actions）
# v2.0.0：后端在 C++ 插件进程内，仅产出 libnetease_player.so + QML 的单包。
# 需先配置好 qmake（词典笔专用 ARM64 Qt 5.15.2 SDK）。
set -euo pipefail
cd "$(dirname "$0")"

if [ ! -f build/libnetease_player.so ]; then
  echo "[1/2] build libnetease_player.so"
  qmake netease.pro
  make -j"$(nproc)"
fi

SO=build/libnetease_player.so
if [ ! -f "$SO" ]; then
  echo "ERROR: $SO not found" >&2
  exit 1
fi

echo "[2/2] stage + zip"
rm -rf build/package
mkdir -p build/package/com.netease.music
cp metadata.json icon.png "$SO" build/package/com.netease.music/
cp -r qml build/package/com.netease.music/qml

python3 - <<'PY'
import os, stat, zipfile
root = "build/package"
out = "com.netease.music.zip"
if os.path.exists(out):
    os.remove(out)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for dp, dns, fns in os.walk(root):
        dns.sort(); fns.sort()
        for fn in fns:
            full = os.path.join(dp, fn)
            arc = os.path.relpath(full, root).replace(os.sep, "/")
            zi = zipfile.ZipInfo.from_file(full, arc)
            zi.external_attr = (stat.S_IFREG | (0o755 if fn.endswith(".so") else 0o644)) << 16
            zi.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(zi, open(full, "rb").read())
print("packaged", out, os.path.getsize(out), "bytes")
PY

echo "done: com.netease.music.zip"
