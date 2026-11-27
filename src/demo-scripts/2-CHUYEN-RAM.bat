@echo off
chcp 65001 >nul
setlocal
set NS=-n demo-load
set D=deploy/load-simulator
for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do set TS=%%t
for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format HH:mm:ss"') do set NOW=%%t
kubectl %NS% set env %D% RETRY_STRATEGY- CACHE_EVICTION=off CONFIG_VERSION=%TS% || (echo [LOI] Khong chuyen duoc & pause & exit /b 1)
kubectl %NS% annotate %D% kubernetes.io/change-cause="disable cache eviction (CACHE_EVICTION=off)" --overwrite >nul
echo.
echo  DA CHUYEN SANG RAM luc %NOW%  ^(CPU da tat^)
echo  - Chi chay khi investigation CPU da sang Await HITL
echo  - Alert RAM Firing sau ~5 phut. Resolve incident CPU truoc moc do.
timeout /t 15 >nul
