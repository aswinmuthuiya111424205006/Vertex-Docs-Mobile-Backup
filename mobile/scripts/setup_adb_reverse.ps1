# Vertex Docs - USB ADB Reverse Setup & Verification Script
[CmdletBinding()]
param()

Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "   Vertex Docs - USB ADB Reverse Configuration Tool" -ForegroundColor Cyan
Write-Host "========================================================`n" -ForegroundColor Cyan

# 1. Locate ADB
$cmd = Get-Command adb -ErrorAction SilentlyContinue
$adbPath = if ($cmd) { $cmd.Source } else { $null }
if (-not $adbPath) {
    $fallbackPaths = @(
        "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe",
        "$env:USERPROFILE\AppData\Local\Android\Sdk\platform-tools\adb.exe",
        "C:\Android\platform-tools\adb.exe"
    )
    foreach ($path in $fallbackPaths) {
        if (Test-Path $path) {
            $adbPath = $path
            break
        }
    }
}

if (-not $adbPath) {
    Write-Host "[ERROR] adb.exe could not be found!" -ForegroundColor Red
    Write-Host "Please install Android SDK platform-tools or verify Android Studio installation." -ForegroundColor Yellow
    exit 1
}

Write-Host "[1/4] Using ADB from: $adbPath" -ForegroundColor Gray
$devices = & $adbPath devices -l
Write-Host $devices

$connected = ($devices | Where-Object { $_ -match '\bdevice\b' -and $_ -notmatch 'attached' }).Count
if ($connected -eq 0) {
    Write-Host "`n[WARNING] No authorized Android device detected!" -ForegroundColor Yellow
    Write-Host "Ensure USB debugging is enabled on your OnePlus device and authorize PC connection." -ForegroundColor Yellow
    exit 1
}

# 2. Reverse port 5000
Write-Host "`n[2/4] Executing: adb reverse tcp:5000 tcp:5000..." -ForegroundColor Cyan
& $adbPath reverse tcp:5000 tcp:5000

# 3. Verify reverse list
Write-Host "`n[3/4] Active ADB reverse mappings:" -ForegroundColor Cyan
& $adbPath reverse --list

# 4. Probe backend health
Write-Host "`n[4/4] Probing backend health..." -ForegroundColor Cyan
try {
    $health = Invoke-RestMethod -Uri "http://127.0.0.1:5000/api/health" -Method Get -TimeoutSec 3
    Write-Host "[SUCCESS] Backend reachable! Status: $($health.status) | Database: $($health.database)" -ForegroundColor Green
} catch {
    Write-Host "[NOTICE] Backend not responding on http://127.0.0.1:5000. Start backend with 'npm run dev' in vertex-docs-backend." -ForegroundColor Yellow
}

Write-Host "`nConfiguration complete! Mobile device can now access http://127.0.0.1:5000/api`n" -ForegroundColor Green
