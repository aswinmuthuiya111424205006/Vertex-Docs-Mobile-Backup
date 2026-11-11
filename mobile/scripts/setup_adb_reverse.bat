@echo off
setlocal enabledelayedexpansion

echo ========================================================
echo   Vertex Docs - USB ADB Reverse Configuration Tool
echo ========================================================
echo.

:: Locate adb executable
where adb >nul 2>nul
if %ERRORLEVEL% equ 0 (
    set ADB_CMD=adb
) else if exist "%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe" (
    set "ADB_CMD=%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe"
) else if exist "%USERPROFILE%\AppData\Local\Android\Sdk\platform-tools\adb.exe" (
    set "ADB_CMD=%USERPROFILE%\AppData\Local\Android\Sdk\platform-tools\adb.exe"
) else (
    echo [ERROR] adb.exe could not be found!
    echo Please install Android SDK platform-tools or add them to your PATH.
    pause
    exit /b 1
)

echo [1/4] Detecting connected Android devices...
"%ADB_CMD%" devices
echo.

echo [2/4] Setting up port reverse mapping: tcp:5000 -^> tcp:5000...
"%ADB_CMD%" reverse tcp:5000 tcp:5000
if %ERRORLEVEL% neq 0 (
    echo.
    echo [WARNING] Failed to configure adb reverse.
    echo Make sure:
    echo  1. USB cable is firmly connected.
    echo  2. USB debugging is ENABLED on your phone (OnePlus).
    echo  3. You accepted the 'Allow USB debugging' prompt on the device screen.
    pause
    exit /b 1
)

echo.
echo [3/4] Verifying active ADB reverse tunnels:
"%ADB_CMD%" reverse --list
echo.

echo [4/4] Testing local backend health endpoint...
powershell -Command "try { $res = Invoke-RestMethod -Uri 'http://127.0.0.1:5000/api/health' -TimeoutSec 3; Write-Host ('[SUCCESS] Backend online: ' + $res.status + ' | DB: ' + $res.database) -ForegroundColor Green } catch { Write-Host ('[NOTICE] Backend is not currently running on port 5000. Start it with: npm run dev') -ForegroundColor Yellow }"

echo.
echo ========================================================
echo   ADB Reverse configuration complete!
echo   Your phone can now access http://127.0.0.1:5000/api
echo ========================================================
echo.
pause
