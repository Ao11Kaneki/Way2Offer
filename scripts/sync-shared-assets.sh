#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC_AGENT="$ROOT_DIR/macos/Sources/Way2Offer/Resources/InterviewAgent"
SRC_ICON="$ROOT_DIR/macos/Packaging/Way2Offer.png"
DST_BACKEND="$ROOT_DIR/web/backend/assets/interview-agent"
DST_FRONTEND="$ROOT_DIR/web/frontend/public"

mkdir -p "$DST_BACKEND/schemas" "$DST_BACKEND/templates" "$DST_FRONTEND"

for file in codetop.json hot100.json topics.json; do
  cp "$SRC_AGENT/$file" "$DST_BACKEND/$file"
done

cp "$SRC_AGENT/templates/demo-bank.json" "$DST_BACKEND/templates/demo-bank.json"
cp "$SRC_AGENT/templates/导入包.json" "$DST_BACKEND/templates/导入包.json"
cp "$SRC_AGENT/templates/项目学习文档模板.md" "$DST_BACKEND/templates/项目学习文档模板.md"
cp "$SRC_AGENT/templates/实习正职复盘文档模板.md" "$DST_BACKEND/templates/实习正职复盘文档模板.md"
cp "$SRC_AGENT/schemas/"*.json "$DST_BACKEND/schemas/"
cp "$SRC_ICON" "$DST_FRONTEND/way2offer-icon.png"

echo "Synced shared assets to web/backend/assets and web/frontend/public"
