param(
  [Parameter(Mandatory=$true)]
  [ValidateSet("customer", "driver", "toko")]
  [string]$App
)

$ErrorActionPreference = "Stop"

$appDirs = @{
  customer = "d:\RideOn\apps\customer_app"
  driver   = "d:\RideOn\apps\driver_app"
  toko     = "d:\RideOn\apps\page_toko"
}
$appDir = $appDirs[$App]
$pubspec = Get-Content (Join-Path $appDir "pubspec.yaml") -Raw
$releaseVersion = ""
if ($pubspec -match 'version:\s*([0-9]+\.[0-9]+\.[0-9]+\+[0-9]+)') {
  $releaseVersion = $Matches[1]
}
$sb = "$env:USERPROFILE\.shorebird\bin\shorebird.bat"
if (Get-Command shorebird -ErrorAction SilentlyContinue) { $sb = "shorebird" }

Write-Host "=== Pushing Shorebird OTA patch for $App ($releaseVersion) ===" -ForegroundColor Cyan
Push-Location $appDir
try {
  $argsList = @('patch', '--platforms=android', '--track=stable')
  if ($releaseVersion -ne "") { $argsList += "--release-version=$releaseVersion" }
  $argsList += @('--', '--android-skip-build-dependency-validation')
  & $sb @argsList
  if (-not $?) { throw "shorebird patch gagal" }
} finally {
  Pop-Location
}
Write-Host "OK: OTA patch dikirim! User otomatis menerima update tanpa layar Install APK." -ForegroundColor Green
