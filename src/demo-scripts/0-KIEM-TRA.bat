@echo off
chcp 65001 >nul
setlocal
set NS=-n demo-load
set D=deploy/load-simulator
for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do set TS=%%t
for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format HH:mm:ss"') do set NOW=%%t
kubectl %NS% get %D% >nul 2>&1 || (echo [LOI] Khong doc duoc cluster - kiem kubectl context va AWS login & pause & exit /b 1)
echo === Pod ===
kubectl %NS% get pods
echo.
echo === Bien loi (phai trong) ===
kubectl %NS% set env %D% --list | findstr /r "RETRY_STRATEGY CACHE_EVICTION" || echo  Sach: khong co bien loi
echo.
echo === 8 dong log moi nhat ===
kubectl %NS% logs %D% --tail=8
pause
