#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC_AGENT="$ROOT_DIR/macos/Sources/Way2Offer/Resources/InterviewAgent"
SRC_ICON="$ROOT_DIR/macos/Packaging/Way2Offer.png"
DST_BACKEND="$ROOT_DIR/web/backend/assets/interview-agent"
DST_FRONTEND="$ROOT_DIR/web/frontend/public"

mkdir -p "$DST_BACKEND/schemas" "$DST_BACKEND/templates" "$DST_FRONTEND"

for file in codetop.json hot100.json topics.json AGENT.md AGENTS.md CLAUDE.md GEMINI.md 资料格式.md tools/library.py; do
  mkdir -p "$DST_BACKEND/$(dirname "$file")"
  cp "$SRC_AGENT/$file" "$DST_BACKEND/$file"
done
for dir in .agents .cursor .github schemas templates; do
  mkdir -p "$DST_BACKEND/$dir"
  rsync -a --exclude='.DS_Store' --exclude='__pycache__' "$SRC_AGENT/$dir/" "$DST_BACKEND/$dir/"
done
cp "$SRC_ICON" "$DST_FRONTEND/way2offer-icon.png"

echo "Synced shared assets to web/backend/assets and web/frontend/public"
