$ErrorActionPreference = "Stop"

$vulkanVersion = $env:VULKAN_SDK_VERSION
if ([string]::IsNullOrWhiteSpace($vulkanVersion)) {
    throw "VULKAN_SDK_VERSION is not set"
}

# LunarG は公開から 2 年を過ぎた SDK を配布から外す。404 になったら scripts/vulkan-sdk-version.env の版を上げる。
# ファイル名は 1.4.313.0 以降の形（1.4.309.0 以前は VulkanSDK-<版>-Installer.exe）。
$installerUrl = "https://sdk.lunarg.com/sdk/download/$vulkanVersion/windows/vulkansdk-windows-X64-$vulkanVersion.exe"
$installerPath = "$env:TEMP\VulkanSDK-Installer.exe"

Write-Host "Downloading Vulkan SDK $vulkanVersion..."
Invoke-WebRequest -Uri $installerUrl -OutFile $installerPath

Write-Host "Installing Vulkan SDK..."
$installer = Start-Process -FilePath $installerPath -ArgumentList "--accept-licenses --default-answer --confirm-command install" -Wait -PassThru
if ($installer.ExitCode -ne 0) {
    throw "Vulkan SDK installer failed with exit code $($installer.ExitCode)"
}

$vulkanPath = "C:\VulkanSDK\$vulkanVersion"
if (-not (Test-Path -LiteralPath "$vulkanPath\Bin")) {
    throw "Vulkan SDK was not installed at $vulkanPath"
}

echo "VULKAN_SDK=$vulkanPath" >> $env:GITHUB_ENV
echo "$vulkanPath\Bin" >> $env:GITHUB_PATH
