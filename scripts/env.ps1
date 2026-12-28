# 本地工具链环境脚本：仅影响当前 PowerShell 会话，不修改全局或用户环境变量
# 用法（在项目根目录）： . .\scripts\env.ps1
#
# 工具链放在纯 ASCII 路径下（Flutter 的 impellerc 不支持含中文的路径参数）：
#   D:\ebook_reader_tools\flutter         Flutter SDK
#   D:\ebook_reader_tools\jdk\current     OpenJDK 17
#   D:\ebook_reader_tools\android-sdk     Android SDK

$ErrorActionPreference = 'Stop'
$tooling = 'D:\ebook_reader_tools'

$env:JAVA_HOME = Join-Path $tooling 'jdk\current'
$env:ANDROID_HOME = Join-Path $tooling 'android-sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'

$prepend = @(
    (Join-Path $tooling 'flutter\bin'),
    (Join-Path $env:JAVA_HOME 'bin'),
    (Join-Path $env:ANDROID_HOME 'cmdline-tools\latest\bin'),
    (Join-Path $env:ANDROID_HOME 'platform-tools')
)
$env:PATH = ($prepend -join ';') + ';' + $env:PATH

Write-Host "JAVA_HOME=$env:JAVA_HOME"
Write-Host "ANDROID_HOME=$env:ANDROID_HOME"
Write-Host "FLUTTER=$((Join-Path $tooling 'flutter\bin\flutter.bat'))"
