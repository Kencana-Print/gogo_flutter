@echo off
setlocal

title GoGo Launcher
echo ========================================================
echo               GOGO APPLICATION LAUNCHER
echo ========================================================
echo.

:: Menentukan direktori backend dan flutter
if exist "%~dp0gogo_backend" (
    set "BACKEND_DIR=%~dp0gogo_backend"
    set "FLUTTER_DIR=%~dp0gogo_flutter"
) else (
    set "BACKEND_DIR=%~dp0..\gogo_backend"
    set "FLUTTER_DIR=%~dp0."
)

:: 1. Cek dan Jalankan Backend port 4000
netstat -ano | findstr ":4000" | findstr "LISTENING" >nul
if errorlevel 1 (
    echo [1/3] Menjalankan Backend Node.js port 4000...
    start "GoGo Backend" cmd /k "cd /d "%BACKEND_DIR%" && npm start"
    ping 127.0.0.1 -n 3 >nul
) else (
    echo [1/3] Backend sudah aktif di port 4000.
)

:: 2. Jalankan Flutter Web Server port 4001
echo [2/3] Menjalankan Flutter Web di port 4001...
start "GoGo Flutter Web" cmd /k "cd /d "%FLUTTER_DIR%" && flutter run -d web-server --web-port=4001"

:: 3. Buka browser ke port 4001
echo [3/3] Membuka browser ke http://localhost:4001...
ping 127.0.0.1 -n 5 >nul
start http://localhost:4001

echo.
echo ========================================================
echo GoGo Web siap dibuka di: http://localhost:4001
echo Catatan:
echo - Jangan tutup jendela terminal Flutter/Backend.
echo - Tekan 'r' di terminal Flutter untuk Hot Reload.
echo ========================================================
echo.
