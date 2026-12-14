param(
    [string]$OhosSdk = "D:\harmony\DevEco Studio\sdk\default\openharmony",
    [switch]$Release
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

Push-Location "$PSScriptRoot\..\crates\ohmykitty-ohos"
try {
    $args = @("build", "--arch", "arm64")
    if ($Release) {
        $args += "--release"
    }
    Write-Host "Building ohmykitty-ohos with OHOS_NDK_HOME=$shortSdk ..."
    & ohrs @args
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
} finally {
    Pop-Location
}
