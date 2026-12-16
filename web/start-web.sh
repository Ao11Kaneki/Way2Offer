#!/usr/bin/env bash
set -euo pipefail

WEB_DIR="$(cd "$(dirname "$0")" && pwd)"
PORT="${WAY2OFFER_HOST_PORT:-${WAY2OFFER_PORT:-8080}}"
DATA_DIR="${WAY2OFFER_DATA_DIR:-$WEB_DIR/data}"
PID_FILE="$DATA_DIR/.way2offer-web.pid"
LOG_FILE="$DATA_DIR/way2offer-web.log"
BIN_PATH="$WEB_DIR/backend/bin/way2offer-web"
HEALTH_URL="http://127.0.0.1:${PORT}/api/health"
OPEN_URL="http://localhost:${PORT}"

ACTION="start"
AUTO_OPEN=1

for arg in "$@"; do
  case "$arg" in
    stop|status|start|restart|rebuild) ACTION="$arg" ;;
    --no-open) AUTO_OPEN=0 ;;
    -h|--help)
      cat <<EOF
用法: $(basename "$0") [start|restart|rebuild|stop|status] [--no-open]

环境变量（均可选）:
  WAY2OFFER_PORT=8080          监听端口（默认 8080）
  WAY2OFFER_DATA_DIR=...       数据目录（默认 web/data）
  WAY2OFFER_OBSIDIAN_DIR=...   Obsidian 同步目录
  WAY2OFFER_ACCESS_TOKEN=...   公网单密码保护口令
  WAY2OFFER_MODE=local|docker  强制本地二进制或 Docker（默认自动检测）
EOF
      exit 0
      ;;
  esac
done

is_healthy() {
  curl -sf --max-time 1 "$HEALTH_URL" 2>/dev/null | grep -q '"ok":true'
}

open_browser() {
  [ "$AUTO_OPEN" -eq 1 ] || return 0
  if command -v open >/dev/null 2>&1; then
    open "$OPEN_URL" >/dev/null 2>&1 || true
  elif command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$OPEN_URL" >/dev/null 2>&1 || true
  fi
}

wait_healthy() {
  local max_tries="${1:-30}"
  local i=0
  while [ "$i" -lt "$max_tries" ]; do
    if is_healthy; then
      return 0
    fi
    sleep 0.5
    i=$((i + 1))
  done
  return 1
}

stop_service() {
  local stopped=0
  if [ -f "$PID_FILE" ]; then
    local pid
    pid="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
      for _ in $(seq 1 15); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.2
      done
      echo "已停止本地 Way2Offer Web 进程 (PID $pid)"
      stopped=1
    fi
    rm -f "$PID_FILE"
  fi
  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    if docker compose -f "$WEB_DIR/docker-compose.yml" ps -q 2>/dev/null | grep -q .; then
      docker compose -f "$WEB_DIR/docker-compose.yml" down >/dev/null
      echo "已停止 Docker Way2Offer Web 容器"
      stopped=1
    fi
  fi
  if [ "$stopped" -eq 0 ]; then
    echo "未检测到正在运行的 Way2Offer Web 服务。"
  fi
}

sources_newer_than_bin() {
  [ -x "$BIN_PATH" ] || return 0
  local hit
  hit="$(find \
    "$WEB_DIR/frontend/src" \
    "$WEB_DIR/frontend/index.html" \
    "$WEB_DIR/frontend/public" \
    "$WEB_DIR/backend/cmd" \
    "$WEB_DIR/backend/internal" \
    -newer "$BIN_PATH" \
    ! -path '*/httpapi/dist/*' \
    ! -name '*_test.go' \
    -type f 2>/dev/null | head -n 1 || true)"
  [ -n "$hit" ]
}

build_local_bin() {
  if ! command -v go >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
    return 1
  fi
  echo "检测到代码变动或首次构建，正在编译 Way2Offer Web 单二进制…"
  if [ ! -d "$WEB_DIR/frontend/node_modules" ]; then
    (cd "$WEB_DIR/frontend" && npm ci)
  fi
  (cd "$WEB_DIR" && make build)
}

if [ "$ACTION" = "stop" ]; then
  stop_service
  exit 0
fi

if [ "$ACTION" = "status" ]; then
  if is_healthy; then
    echo "运行中：${OPEN_URL}"
    exit 0
  else
    echo "未运行（端口 ${PORT}）"
    exit 1
  fi
fi

mkdir -p "$DATA_DIR"
MODE="${WAY2OFFER_MODE:-auto}"
USE_DOCKER=0
if [ "$MODE" = "docker" ] || { [ "$MODE" = "auto" ] && command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }; then
  USE_DOCKER=1
fi

if [ "$ACTION" = "rebuild" ]; then
  if [ "$USE_DOCKER" -eq 1 ]; then
    WAY2OFFER_HOST_PORT="$PORT" docker compose -f "$WEB_DIR/docker-compose.yml" up -d --build
    wait_healthy 60 && echo "Way2Offer Web 已重新构建并就绪：${OPEN_URL}" && open_browser && exit 0
    exit 1
  fi
  build_local_bin
  stop_service
elif [ "$ACTION" = "restart" ]; then
  stop_service
fi

# 本地模式下：如果源码比已编译二进制新且本机有 Go+Node，自动重编
if [ "$USE_DOCKER" -eq 0 ] && [ -x "$BIN_PATH" ] && sources_newer_than_bin; then
  build_local_bin || true
fi

# 1. 已在运行：若本机二进制比当前运行进程更新则自动平滑重启，否则 0 秒直达浏览器
if is_healthy; then
  if [ "$USE_DOCKER" -eq 0 ] && [ -f "$PID_FILE" ] && [ -x "$BIN_PATH" ] && [ "$BIN_PATH" -nt "$PID_FILE" ]; then
    echo "检测到新版 Way2Offer Web 二进制，正在自动重启服务…"
    stop_service
  else
    echo "Way2Offer Web 已在运行：${OPEN_URL}"
    open_browser
    exit 0
  fi
fi

# 2. 优先使用正在运行的 Docker（自动常驻后台）
if [ "$USE_DOCKER" -eq 1 ]; then
  echo "正在通过 Docker 启动 Way2Offer Web（端口 ${PORT}）…"
  WAY2OFFER_HOST_PORT="$PORT" docker compose -f "$WEB_DIR/docker-compose.yml" up -d
  if wait_healthy 60; then
    echo "Way2Offer Web 已就绪：${OPEN_URL}"
    open_browser
    exit 0
  fi
  echo "错误：Docker 容器启动超时，请运行 docker compose -f \"${WEB_DIR}/docker-compose.yml\" logs 查看日志。" >&2
  exit 1
fi

# 3. 否则使用本机单二进制（不存在时若具备 Node+Go 自动编译）
if [ ! -x "$BIN_PATH" ]; then
  if ! build_local_bin; then
    echo "未找到已编译二进制，且 Docker 未启动。请二选一：" >&2
    echo "  1) 启动 Docker Desktop 后重新运行本脚本（推荐，免装编译环境）" >&2
    echo "  2) 安装 Go 1.24+ 与 Node.js 20+ 后重新运行本脚本自动编译" >&2
    exit 1
  fi
fi

echo "正在后台启动本机 Way2Offer Web（端口 ${PORT}，数据目录 ${DATA_DIR}）…"
WAY2OFFER_PORT="$PORT" \
WAY2OFFER_DATA_DIR="$DATA_DIR" \
WAY2OFFER_OBSIDIAN_DIR="${WAY2OFFER_OBSIDIAN_DIR:-}" \
WAY2OFFER_ACCESS_TOKEN="${WAY2OFFER_ACCESS_TOKEN:-}" \
  nohup "$BIN_PATH" >"$LOG_FILE" 2>&1 &
NEW_PID=$!
echo "$NEW_PID" >"$PID_FILE"

if wait_healthy 30; then
  echo "Way2Offer Web 已就绪：${OPEN_URL}（日志：${LOG_FILE}）"
  echo "提示：日常可在 Chrome/Edge 地址栏点击「安装应用」生成桌面图标；停止服务请运行 ./start-web.sh stop"
  open_browser
  exit 0
fi

echo "错误：服务启动失败，最近日志如下：" >&2
tail -n 20 "$LOG_FILE" >&2 || true
rm -f "$PID_FILE"
exit 1
