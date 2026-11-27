@echo off
chcp 65001 >nul
setlocal
set NS=-n demo-load
set D=deploy/load-simulator
for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do set TS=%%t
for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format HH:mm:ss"') do set NOW=%%t
kubectl %NS% set env %D% --list | findstr /r "RETRY_STRATEGY CACHE_EVICTION" >nul && (
  echo [DUNG LAI] Dang con bien loi tren Deployment. Chay 3-DUNG.bat truoc.
  pause & exit /b 1
)
kubectl %NS% set env %D% RETRY_STRATEGY=aggressive CONFIG_VERSION=%TS% || (echo [LOI] Khong ban duoc & pause & exit /b 1)
kubectl %NS% annotate %D% kubernetes.io/change-cause="enable aggressive retry strategy (RETRY_STRATEGY=aggressive)" --overwrite >nul
echo.
echo  DA BAN CPU luc %NOW%
echo  - Loi bat dau sau ~75 giay
echo  - Alert Firing sau ~5 phut  ^(bam Run sau Firing 2-3 phut^)
echo  - Tu dung sau 30 phut, hoac chay 3-DUNG.bat
timeout /t 15 >nul
