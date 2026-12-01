# Prepares a Windows shell to build Note67: whisper.cpp with its Vulkan
# (GPU) backend, optimized, plus the Vulkan loader the installer ships.
#
#   Locally:  . .\scripts\setup-windows-build.ps1   (dot-source, then build)
#   CI:       run it as a step; it exports to $GITHUB_ENV / $GITHUB_PATH
#
# What it sets, and why:
#
# - VULKAN_SDK: whisper-rs-sys needs the SDK (headers, vulkan-1.lib, glslc)
#   to build ggml-vulkan. On CI it installs the pinned SDK; locally it only
#   looks for one (install it with `winget install KhronosGroup.VulkanSDK`).
#
# - CMAKE_GENERATOR=Ninja: under the default Visual Studio generator, cmake-rs
#   overwrites CMAKE_<LANG>_FLAGS_RELEASE with flags that have no /O2, so
#   whisper.cpp was built unoptimized (177 s for 5 s of audio on a Ryzen 7
#   5700X, against 12 s optimized). With Ninja CMake keeps its own
#   /O2 /Ob2. The VS generator's deeper build tree also breaks ggml-vulkan's
#   shader generator on path length.
#
# - CARGO_TARGET_DIR, short: ggml-vulkan builds its shader generator as a
#   nested CMake project ~220 characters below the target dir, so with
#   Windows' 260-character path limit the target dir must stay under ~35.
#   It goes beside the checkout, in .\t of the parent directory, unless
#   CARGO_TARGET_DIR is already set.
#
# - src-tauri\vulkan\vulkan-1.dll, from fetch-vulkan-runtime.ps1: bundled
#   beside note67.exe (tauri.windows.conf.json) so the app starts on a PC
#   with no Vulkan driver, and runs whisper on the CPU there.

$ErrorActionPreference = 'Stop'

$SdkVersion = '1.4.363.0'
$SdkSha256 = '94a82d378f7a5e3e54c9db7d2fb7016af136e14ac0a18dbf0f2f67a36352d141'
$MaxTargetDirLength = 35

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

function Set-BuildEnv([string]$Name, [string]$Value) {
    Set-Item -Path "env:$Name" -Value $Value
    if ($env:GITHUB_ENV) { "$Name=$Value" | Out-File -FilePath $env:GITHUB_ENV -Append -Encoding utf8 }
    Write-Host "$Name=$Value"
}

function Add-BuildPath([string]$Dir) {
    $env:PATH = "$Dir;$env:PATH"
    if ($env:GITHUB_PATH) { $Dir | Out-File -FilePath $env:GITHUB_PATH -Append -Encoding utf8 }
    Write-Host "PATH += $Dir"
}

# --- Vulkan SDK ---------------------------------------------------------------
$Sdk = $env:VULKAN_SDK
if (-not $Sdk) { $Sdk = [Environment]::GetEnvironmentVariable('VULKAN_SDK', 'Machine') }
if (-not $Sdk -or -not (Test-Path (Join-Path $Sdk 'Lib\vulkan-1.lib'))) {
    if (-not $env:CI) {
        throw "Vulkan SDK not found. Install it with: winget install KhronosGroup.VulkanSDK"
    }
    $Sdk = "C:\VulkanSDK\$SdkVersion"
    $Installer = Join-Path ([System.IO.Path]::GetTempPath()) "vulkansdk-$SdkVersion.exe"
    $Url = "https://sdk.lunarg.com/sdk/download/$SdkVersion/windows/vulkansdk-windows-X64-$SdkVersion.exe"
    Write-Host "Downloading $Url"
    Invoke-WebRequest -Uri $Url -OutFile $Installer -UseBasicParsing
    $Actual = (Get-FileHash $Installer -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($Actual -ne $SdkSha256) { throw "Vulkan SDK checksum mismatch: expected $SdkSha256, got $Actual" }
    & $Installer --root $Sdk --accept-licenses --default-answer --confirm-command install | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Vulkan SDK install failed ($LASTEXITCODE)" }
    Remove-Item $Installer
}
Set-BuildEnv 'VULKAN_SDK' $Sdk
Add-BuildPath (Join-Path $Sdk 'Bin')

# --- Ninja --------------------------------------------------------------------
if (-not (Get-Command ninja -ErrorAction SilentlyContinue)) {
    $VsWhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $Vs = if (Test-Path $VsWhere) { & $VsWhere -latest -products * -property installationPath } else { $null }
    $VsNinja = if ($Vs) { Join-Path $Vs 'Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja' } else { $null }
    if ($VsNinja -and (Test-Path (Join-Path $VsNinja 'ninja.exe'))) {
        Add-BuildPath $VsNinja
    } else {
        throw "Ninja not found. Install Visual Studio's 'C++ CMake tools for Windows' component, or put ninja.exe on PATH."
    }
}
Set-BuildEnv 'CMAKE_GENERATOR' 'Ninja'

# --- Short target dir -----------------------------------------------------------
$TargetDir = $env:CARGO_TARGET_DIR
if (-not $TargetDir) { $TargetDir = Join-Path (Split-Path $RepoRoot -Parent) 't' }
if ($TargetDir.Length -gt $MaxTargetDirLength) {
    throw "CARGO_TARGET_DIR '$TargetDir' is longer than $MaxTargetDirLength characters; ggml-vulkan's build would pass Windows' path limit. Set CARGO_TARGET_DIR to a shorter path (for example C:\t) and run this again."
}
Set-BuildEnv 'CARGO_TARGET_DIR' $TargetDir

# --- Vulkan loader to bundle --------------------------------------------------
& (Join-Path $PSScriptRoot 'fetch-vulkan-runtime.ps1')
