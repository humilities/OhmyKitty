param(
    [string]$OhosSdk = "D:\harmony\DevEco Studio\sdk\default\openharmony",
    [switch]$DebugBuild,
    [switch]$UseRsproxy
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $OhosSdk)) {
    throw "HarmonyOS OpenHarmony SDK not found at: $OhosSdk"
}

# Resolve Windows 8.3 short path so ohrs/cc-rs won't split spaces in "DevEco Studio"
$shortSdk = (cmd /c "for %I in (`"$OhosSdk`") do @echo %~sI").Trim()
$env:OHOS_NDK_HOME = $shortSdk
$env:HTTP_PROXY = ""
$env:HTTPS_PROXY = ""
$env:http_proxy = ""
$env:https_proxy = ""
$env:CARGO_HTTP_PROXY = ""

$repoRoot = Resolve-Path "$PSScriptRoot\.."
$crateDir = Join-Path $repoRoot "crates\ohmykitty-ohos"

Push-Location $crateDir
try {
    $args = @("build", "--arch", "arm64")
    if (-not $DebugBuild) {
        $args += "--release"
    }
    if ($UseRsproxy) {
        $args += @(
            "--",
            "--config", 'source.crates-io.replace-with="rsproxy-sparse"',
            "--config", 'source.rsproxy-sparse.registry="sparse+https://rsproxy.cn/index/"',
            "--config", 'http.proxy=""'
        )
    }
    Write-Host "Building ohmykitty-ohos ($(if ($DebugBuild) { 'debug' } else { 'release' })) with OHOS_NDK_HOME=$shortSdk ..."
    & ohrs @args
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
} finally {
    Pop-Location
}

# Auto-sync .so and index.d.ts into harmony/entry if the DevEco Studio project exists
$harmonyEntry = Join-Path $repoRoot "harmony\entry"
if (Test-Path $harmonyEntry) {
    $libsDir = Join-Path $harmonyEntry "libs\arm64-v8a"
    $typesDir = Join-Path $harmonyEntry "src\main\cpp\types\libohmykitty_ohos"
    New-Item -ItemType Directory -Force -Path $libsDir, $typesDir | Out-Null

    Copy-Item (Join-Path $crateDir "dist\arm64-v8a\libohmykitty_ohos.so") (Join-Path $libsDir "libohmykitty_ohos.so") -Force
    Copy-Item (Join-Path $crateDir "dist\index.d.ts") (Join-Path $typesDir "index.d.ts") -Force

    $ohPkgPath = Join-Path $typesDir "oh-package.json5"
    if (-not (Test-Path $ohPkgPath)) {
        @'
{
  "name": "libohmykitty_ohos.so",
  "types": "./index.d.ts",
  "version": "0.1.0",
  "description": "OhmyKitty Rust NAPI + XComponent GPU Terminal Engine"
}
'@ | Set-Content -Path $ohPkgPath -Encoding UTF8
    }

    Write-Host "Synced libohmykitty_ohos.so and index.d.ts into harmony/entry!" -ForegroundColor Green
} else {
    Write-Host "Build succeeded. Create DevEco Studio project at '$repoRoot\harmony' to auto-sync .so." -ForegroundColor Yellow
}
