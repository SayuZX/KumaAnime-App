param(
  [Parameter(ValueFromRemainingArguments=$true)]
  [string[]]$ExtraArgs
)
$ErrorActionPreference = "Stop"
$root = (Resolve-Path "$PSScriptRoot/..").Path
Set-Location $root

Write-Host "[kuma] step 1/3 obfuscating -> lib/core/app/kumaHiddenAssets.dart"
dart run tool/obfuscate_assets.dart
if ($LASTEXITCODE -ne 0) { throw "obfuscate failed" }

Write-Host "[kuma] step 2/3 pub get"
flutter pub get | Out-Null

Write-Host "[kuma] step 3/3 flutter build apk --release (FEAP packed assets)"
$dartDefines = @()
if (!$env:KUMA_BENCH_VERSION) {
  $release = node tool/updates/version.cjs | ConvertFrom-Json
  if ($LASTEXITCODE -ne 0) { throw "Version reservation failed" }
  $dartDefines += "--dart-define=NOVA_DISPLAY_VERSION=$($release.displayVersion)"
  $dartDefines += "--build-name=$($release.semanticVersion)"
  $dartDefines += "--build-number=$($release.androidCode)"
}
flutter build apk --release @ExtraArgs @dartDefines --tree-shake-icons --split-debug-info=build/debug-info/arm64-v8a

if ($LASTEXITCODE -ne 0) { throw "Packed APK build failed. Use a configured macOS or Linux build host." }
