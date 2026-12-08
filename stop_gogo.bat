@echo off
title GoGo Stopper
echo ========================================================
echo              MENGHENTIKAN GOGO APPLICATION
echo ========================================================
echo.

echo Menghentikan proses di port 4000 (Backend)...
for /f "tokens=5" %%a in ('netstat -aon ^| findstr ":4000" ^| findstr "LISTENING"') do (
    echo Menutup PID: %%a
    taskkill /F /PID %%a >nul 2>&1
)

echo Menghentikan proses di port 4001 (Flutter Web)...
for /f "tokens=5" %%a in ('netstat -aon ^| findstr ":4001" ^| findstr "LISTENING"') do (
    echo Menutup PID: %%a
    taskkill /F /PID %%a >nul 2>&1
)

echo.
echo Semua service GoGo telah dihentikan.
ping 127.0.0.1 -n 3 >nul
