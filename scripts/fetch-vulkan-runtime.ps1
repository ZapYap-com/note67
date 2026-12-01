# Fetches the Vulkan loader (vulkan-1.dll) that the Windows build ships next
# to note67.exe, into src-tauri/vulkan/ (gitignored).
#
# whisper.cpp runs on the GPU through Vulkan on Windows, and the exe links
# vulkan-1.dll. GPU drivers install it, but a PC with no Vulkan driver (a VM,
# Windows Server, a basic display adapter) has none, and the app would not
# start. With the loader beside the exe it always starts: with no driver
# behind the loader, ggml's Vulkan init fails and whisper stays on the CPU.
#
# The loader is LunarG's redistributable runtime (MIT / Apache-2.0), pinned
# by version and SHA-256.

$ErrorActionPreference = 'Stop'

$Version = '1.4.363.0'
$Sha256 = 'a25a927aa8b9f0371048f1861cf88ac3b9bc9b1fb332c42d897c8ab32695769a'
$Url = "https://sdk.lunarg.com/sdk/download/$Version/windows/VulkanRT-X64-$Version-Components.zip"

$Dest = Join-Path $PSScriptRoot '..\src-tauri\vulkan'
$Dll = Join-Path $Dest 'vulkan-1.dll'

if ((Test-Path $Dll) -and ((Get-Item $Dll).VersionInfo.FileVersion -eq $Version)) {
    Write-Host "Vulkan runtime $Version already in $Dest"
    exit 0
}

$Work = Join-Path ([System.IO.Path]::GetTempPath()) "note67-vulkanrt-$Version"
if (Test-Path $Work) { Remove-Item $Work -Recurse -Force }
New-Item -ItemType Directory -Path $Work | Out-Null
$Zip = Join-Path $Work 'runtime.zip'

Write-Host "Downloading $Url"
Invoke-WebRequest -Uri $Url -OutFile $Zip -UseBasicParsing

$Actual = (Get-FileHash $Zip -Algorithm SHA256).Hash.ToLowerInvariant()
if ($Actual -ne $Sha256) {
    throw "Vulkan runtime checksum mismatch: expected $Sha256, got $Actual"
}

Expand-Archive -Path $Zip -DestinationPath $Work
$Root = Join-Path $Work "VulkanRT-X64-$Version-Components"

New-Item -ItemType Directory -Path $Dest -Force | Out-Null
Copy-Item (Join-Path $Root 'x64\vulkan-1.dll') $Dest -Force
Copy-Item (Join-Path $Root 'VulkanRT-License.txt') $Dest -Force
Remove-Item $Work -Recurse -Force

Write-Host "Vulkan runtime $Version -> $Dest"
