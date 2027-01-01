# 打包脚本 - 生成 com.netease.music.zip
# v2.0.0：后端已并入 C++ 插件进程，包内只有 .so + qml + metadata + icon，不再带 server 二进制。
# 用法：pwsh -File .\package.ps1
# .so 来自 CI 产物（build\libnetease_player.so）或本机 qmake 构建。

$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$out = Join-Path $root "com.netease.music.zip"
$stageRoot = Join-Path $root "build\package"
$stage = Join-Path $stageRoot "com.netease.music"

function Find-FirstFile([string[]]$candidates) {
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c -PathType Leaf) { return (Resolve-Path -LiteralPath $c).Path }
    }
    return $null
}

$so = Find-FirstFile @(
    (Join-Path $root "build\libnetease_player.so"),
    (Join-Path $root "libnetease_player.so")
)
if (-not $so) {
    throw "找不到 libnetease_player.so。请从 GitHub Actions 下载后放到 build\libnetease_player.so，或在本机用 qmake netease.pro && make 构建。"
}

# ── 组装临时目录 ──
if (Test-Path -LiteralPath $stageRoot) { Remove-Item -LiteralPath $stageRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $stage | Out-Null

Copy-Item -LiteralPath (Join-Path $root "metadata.json") -Destination $stage
Copy-Item -LiteralPath (Join-Path $root "icon.png") -Destination $stage
Copy-Item -LiteralPath $so -Destination (Join-Path $stage "libnetease_player.so")
Copy-Item -LiteralPath (Join-Path $root "qml") -Destination $stage -Recurse

# ── 生成 zip（顶层目录 com.netease.music/，与 BiliPocket / qqmusic 的包结构一致）──
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $stage,
    $out,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $true
)

# CreateFromDirectory 不写 Unix 权限位；给 .so 补 0755
$zip = [System.IO.Compression.ZipFile]::Open($out, [System.IO.Compression.ZipArchiveMode]::Update)
try {
    $execMode = [Convert]::ToInt32("100755", 8) -shl 16
    foreach ($entry in $zip.Entries) {
        if ($entry.Name -eq "libnetease_player.so") { $entry.ExternalAttributes = $execMode }
    }
} finally {
    $zip.Dispose()
}

$size = (Get-Item -LiteralPath $out).Length / 1MB
Write-Host ("打包完成: {0} ({1:N2} MB)" -f $out, $size)
Write-Host "插件目录: com.netease.music/（metadata.json / icon.png / libnetease_player.so / qml/）"
