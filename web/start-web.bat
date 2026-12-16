@echo off
setlocal enabledelayedexpansion
chcp 65001 >nul 2>nul

set "WEB_DIR=%~dp0"
if "%WEB_DIR:~-1%"=="\" set "WEB_DIR=%WEB_DIR:~0,-1%"
if "%WAY2OFFER_HOST_PORT%"=="" (
  if "%WAY2OFFER_PORT%"=="" (set "PORT=8080") else (set "PORT=%WAY2OFFER_PORT%")
) else (
  set "PORT=%WAY2OFFER_HOST_PORT%"
)
if "%WAY2OFFER_DATA_DIR%"=="" (set "DATA_DIR=%WEB_DIR%\data") else (set "DATA_DIR=%WAY2OFFER_DATA_DIR%")
set "BIN_PATH=%WEB_DIR%\backend\bin\way2offer-web.exe"
set "HEALTH_URL=http://127.0.0.1:%PORT%/api/health"
set "OPEN_URL=http://localhost:%PORT%"

if /i "%~1"=="stop" (
  taskkill /im way2offer-web.exe /f >nul 2>nul && echo 已停止本地 Way2Offer Web 进程
  docker info >nul 2>nul && docker compose -f "%WEB_DIR%\docker-compose.yml" down >nul 2>nul
  goto :eof
)

if /i "%~1"=="restart" (
  taskkill /im way2offer-web.exe /f >nul 2>nul
  docker info >nul 2>nul && docker compose -f "%WEB_DIR%\docker-compose.yml" down >nul 2>nul
)

curl -sf --max-time 1 "%HEALTH_URL%" 2>nul | findstr /c:"\"ok\":true" >nul
if %errorlevel%==0 (
  echo Way2Offer Web 已在运行：%OPEN_URL%
  start "" "%OPEN_URL%"
  goto :eof
)

if not exist "%DATA_DIR%" mkdir "%DATA_DIR%"

if /i not "%WAY2OFFER_MODE%"=="local" (
  docker info >nul 2>nul
  if !errorlevel!==0 (
    echo 正在通过 Docker 启动 Way2Offer Web（端口 %PORT%）...
    set "WAY2OFFER_HOST_PORT=%PORT%"
    docker compose -f "%WEB_DIR%\docker-compose.yml" up -d
    goto :wait_ready
  )
)

if not exist "%BIN_PATH%" (
  where go >nul 2>nul && where npm >nul 2>nul
  if !errorlevel!==0 (
    echo 首次运行，正在编译 Way2Offer Web 单二进制...
    pushd "%WEB_DIR%\frontend"
    if not exist "node_modules" call npm ci
    call npm run build
    popd
    if exist "%WEB_DIR%\backend\internal\httpapi\dist" rmdir /s /q "%WEB_DIR%\backend\internal\httpapi\dist"
    xcopy /e /i /y "%WEB_DIR%\frontend\dist" "%WEB_DIR%\backend\internal\httpapi\dist" >nul
    pushd "%WEB_DIR%\backend"
    go build -trimpath -ldflags="-s -w" -o "%BIN_PATH%" ./cmd/way2offer-web
    popd
  ) else (
    echo 未找到 way2offer-web.exe 且 Docker 未启动。
    echo 请先启动 Docker Desktop 后双击本脚本，或安装 Go 1.24+ 与 Node.js 20+。
    pause
    exit /b 1
  )
)

echo 正在后台启动本机 Way2Offer Web（端口 %PORT%）...
set "WAY2OFFER_PORT=%PORT%"
set "WAY2OFFER_DATA_DIR=%DATA_DIR%"
start "Way2Offer Web" /b "%BIN_PATH%" >"%DATA_DIR%\way2offer-web.log" 2>&1

:wait_ready
for /l %%i in (1,1,40) do (
  curl -sf --max-time 1 "%HEALTH_URL%" 2>nul | findstr /c:"\"ok\":true" >nul
  if !errorlevel!==0 (
    echo Way2Offer Web 已就绪：%OPEN_URL%
    start "" "%OPEN_URL%"
    goto :eof
  )
  timeout /t 1 /nobreak >nul
)

echo 启动超时，请查看 %DATA_DIR%\way2offer-web.log 或 Docker 日志。
pause
exit /b 1
