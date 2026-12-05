# 打包脚本 - 生成 com.netease.music.zip
# 用法：pwsh -File .\package.ps1
#       pwsh -File .\package.ps1 -AllowMissingSo   # 只改 QML 时临时打无 .so 的包
# .so 需要从 GitHub Actions 产物下载后放到 build\libnetease_player.so。
# server 由 build_server.ps1 生成；若没有 Go，则回退使用仓库内预编译的 go_server\server_arm。

param(
    [switch]$AllowMissingSo
)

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

# ── 定位 server ──
$server = Find-FirstFile @(
    (Join-Path $root "server"),
    (Join-Path $root "go_server\server_arm"),
    (Join-Path $root "build\server")
)
if (-not $server) {
    throw "找不到 server 二进制。请先运行 .\build_server.ps1（需要 Go），或把预编译的 server 放到仓库根目录。"
}

# ── 定位插件 .so ──
$so = Find-FirstFile @(
    (Join-Path $root "build\libnetease_player.so"),
    (Join-Path $root "plugin\build\libnetease_player.so"),
    (Join-Path $root "libnetease_player.so")
)
if (-not $so -and -not $AllowMissingSo) {
    throw "找不到 libnetease_player.so。请从 GitHub Actions 下载后放到 build\libnetease_player.so，或加 -AllowMissingSo 只打 QML。"
}

# ── 组装临时目录 ──
if (Test-Path -LiteralPath $stageRoot) { Remove-Item -LiteralPath $stageRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $stage | Out-Null

Copy-Item -LiteralPath (Join-Path $root "metadata.json") -Destination $stage
Copy-Item -LiteralPath (Join-Path $root "icon.png") -Destination $stage
Copy-Item -LiteralPath $server -Destination (Join-Path $stage "server")
if ($so) { Copy-Item -LiteralPath $so -Destination (Join-Path $stage "libnetease_player.so") }
Copy-Item -LiteralPath (Join-Path $root "qml") -Destination $stage -Recurse

if (-not $AllowMissingSo -and -not (Test-Path (Join-Path $stage "libnetease_player.so"))) {
    throw "打包目录里缺少 libnetease_player.so"
}

# ── 生成 zip（带顶层目录 com.netease.music/，与参考插件 qqmusic_plugin.zip 一致）──
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $stage,
    $out,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $true
)

# CreateFromDirectory 不写 Unix 权限位；给 server / .so 补 0755，
# 与参考插件保持一致（设备端仍会 chmod，双保险）。
$zip = [System.IO.Compression.ZipFile]::Open($out, [System.IO.Compression.ZipArchiveMode]::Update)
try {
    $execMode = [Convert]::ToInt32("100755", 8) -shl 16
    foreach ($entry in $zip.Entries) {
        if ($entry.Name -eq "server" -or $entry.Name -eq "libnetease_player.so") {
            $entry.ExternalAttributes = $execMode
        }
    }
} finally {
    $zip.Dispose()
}

$size = (Get-Item -LiteralPath $out).Length / 1MB
Write-Host ("打包完成: {0} ({1:N2} MB)" -f $out, $size)
if ($so) {
    Write-Host "插件目录: com.netease.music/（metadata.json / server / libnetease_player.so / qml/）"
} else {
    Write-Host "插件目录: com.netease.music/（未包含 libnetease_player.so，仅 QML）"
}
