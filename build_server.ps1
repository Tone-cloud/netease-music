# 交叉编译 Go server（linux/arm64），输出到仓库根目录的 server
# 同时刷新仓库内预编译的 go_server\server_arm，方便没有 Go 的机器直接打包。
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot

$go = $null
$cmd = Get-Command go -ErrorAction SilentlyContinue
if ($cmd) {
    $go = $cmd.Source
} else {
    $fallback = Join-Path $env:USERPROFILE "go-sdk\go\bin\go.exe"
    if (Test-Path -LiteralPath $fallback) { $go = $fallback }
}
if (-not $go) {
    throw "找不到 go。请安装 Go 1.24+ 并加入 PATH，或设置 GOROOT。"
}

$env:GOOS = "linux"
$env:GOARCH = "arm64"
$env:CGO_ENABLED = "0"

Push-Location (Join-Path $root "go_server")
try {
    & $go build -trimpath -ldflags "-s -w" -o (Join-Path $root "server") .
    if ($LASTEXITCODE -ne 0) { throw "go build 失败（exit $LASTEXITCODE）" }
} finally {
    Pop-Location
}

Copy-Item -LiteralPath (Join-Path $root "server") -Destination (Join-Path $root "go_server\server_arm") -Force
$size = (Get-Item -LiteralPath (Join-Path $root "server")).Length
Write-Host ("server 编译完成: server ({0:N0} bytes)，已同步 go_server\server_arm" -f $size)
