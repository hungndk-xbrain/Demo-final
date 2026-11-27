@echo off
chcp 65001 >nul
setlocal
set NS=-n demo-load
set D=deploy/load-simulator
for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do set TS=%%t
for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format HH:mm:ss"') do set NOW=%%t
kubectl %NS% get %D% >nul 2>&1 || (echo [LOI] Khong doc duoc cluster - kiem kubectl context va AWS login & pause & exit /b 1)
kubectl %NS% set env %D% --list | findstr /r "RETRY_STRATEGY CACHE_EVICTION" >nul || (kubectl %NS% exec %D% -- python -c "import urllib.request as u; u.urlopen(u.Request('http://127.0.0.1:8080/stop', method='POST'))" >nul & echo  Khong co bien loi: da goi /stop trong pod, khong tao pod moi. & timeout /t 5 >nul & exit /b 0)
kubectl %NS% set env %D% RETRY_STRATEGY- CACHE_EVICTION- CONFIG_VERSION=%TS% || (echo [LOI] Khong dung duoc & pause & exit /b 1)
kubectl %NS% annotate %D% kubernetes.io/change-cause="revert to stable configuration" --overwrite >nul
echo.
echo  DA DUNG HET luc %NOW%. Alert ve Normal sau 2-3 phut.
timeout /t 10 >nul
