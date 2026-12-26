param(
  [Parameter(Mandatory=$true)]
  [ValidateSet("customer", "driver", "toko")]
  [string]$App,

  [string]$OldApk = "",
  [int]$FromBuild = 0,
  [switch]$UseShorebird
)

$ErrorActionPreference = "Stop"

$appDirs = @{
  customer = "d:\RideOn\apps\customer_app"
  driver   = "d:\RideOn\apps\driver_app"
  toko     = "d:\RideOn\apps\page_toko"
}
$appDir = $appDirs[$App]
$downloadsDir = "d:\RideOn\docker\nginx\landing\downloads"

# Read version + build from pubspec.yaml
$pubspec = Get-Content (Join-Path $appDir "pubspec.yaml") -Raw
if ($pubspec -match 'version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)') {
  $ver = $Matches[1]
  $build = [int]$Matches[2]
} else {
  throw "Tidak bisa membaca versi dari $appDir\pubspec.yaml"
}

Write-Host "=== Building $App v$ver+$build (Split ABI arm64-v8a$(if ($UseShorebird) { ' + Shorebird' })) ===" -ForegroundColor Cyan
Push-Location $appDir
try {
  if ($UseShorebird) {
    $sb = "$env:USERPROFILE\.shorebird\bin\shorebird.bat"
    if (Get-Command shorebird -ErrorAction SilentlyContinue) { $sb = "shorebird" }
    "y" | & $sb release android --artifact=apk --target-platform=android-arm64 -- --android-skip-build-dependency-validation
    if (-not $?) { throw "shorebird release gagal" }
  } else {
    flutter build apk --release --split-per-abi --target-platform android-arm64
    if (-not $?) { throw "flutter build apk gagal" }
  }
} finally {
  Pop-Location
}

$builtApk = if ($UseShorebird) {
  Join-Path $appDir "build\app\outputs\flutter-apk\app-release.apk"
} else {
  Join-Path $appDir "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk"
}
$destApk = Join-Path $downloadsDir "rideon-$App-arm64.apk"

$patchInfo = ""
if ($OldApk -ne "" -and (Test-Path $OldApk) -and $FromBuild -gt 0) {
  $patchName = "rideon-$App-$FromBuild-to-$build-arm64.patch"
  $patchPath = Join-Path $downloadsDir $patchName
  Write-Host "=== Generating delta patch $FromBuild -> $build ===" -ForegroundColor Cyan
  node d:\RideOn\scripts\generate_apk_patch.mjs $OldApk $builtApk $patchPath
  if (-not $?) { throw "generate_apk_patch.mjs gagal" }
  node d:\RideOn\scripts\generate_apk_patch.mjs --verify $OldApk $patchPath $builtApk
  if (-not $?) { throw "Verifikasi delta patch gagal" }

  $patchSize = (Get-Item $patchPath).Length
  $patchMb = [math]::Round($patchSize / 1MB, 2)
  Write-Host "OK: $patchPath ($patchMb MB)" -ForegroundColor Green
  $patchInfo = @"
  ('${App}_patch_url_arm64',  'https://rideon.my.id/downloads/$patchName'),
  ('${App}_patch_from_build', '$FromBuild'),
  ('${App}_patch_size_arm64', '$patchSize'),
"@
}

Copy-Item -Force $builtApk $destApk
$sha = (Get-FileHash -Algorithm SHA256 $destApk).Hash.ToLower()
$sizeMb = [math]::Round((Get-Item $destApk).Length / 1MB, 2)
Write-Host "OK: $destApk ($sizeMb MB, SHA-256: $sha)" -ForegroundColor Green

Write-Host ""
Write-Host "=== SQL system_settings untuk rideon-vps ===" -ForegroundColor Yellow
@'
INSERT INTO system_settings (`key`, `value`) VALUES
'@ | Write-Host
@"
  ('${App}_latest_version',    '$ver'),
  ('${App}_latest_build',      '$build'),
  ('${App}_update_url_arm64',  'https://rideon.my.id/downloads/rideon-$App-arm64.apk'),
  ('${App}_apk_sha256_arm64',  '$sha'),
$patchInfo
  ('${App}_update_message',    'Pembaruan RideOn $App v$ver tersedia. Klik Update untuk mengunduh versi terbaru.')
"@ | Write-Host
@'
ON DUPLICATE KEY UPDATE `value` = VALUES(`value`);
'@ | Write-Host
