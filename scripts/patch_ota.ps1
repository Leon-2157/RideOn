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
$sb = "$env:USERPROFILE\.shorebird\bin\shorebird.bat"
if (Get-Command shorebird -ErrorAction SilentlyContinue) { $sb = "shorebird" }

Write-Host "=== Pushing Shorebird OTA patch for $App ===" -ForegroundColor Cyan
Push-Location $appDir
try {
  & $sb patch android
  if (-not $?) { throw "shorebird patch gagal" }
} finally {
  Pop-Location
}
Write-Host "OK: OTA patch dikirim! User otomatis menerima update tanpa layar Install APK." -ForegroundColor Green
