#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT_DIR="$PROJECT_DIR/dist"
APP_ONLY=""
POSITIONAL_SET=0
for ARG in "$@"; do
    case "$ARG" in
        --app-only)
            APP_ONLY="--app-only"
            ;;
        -*)
            printf 'Usage: %s [output-dir] [--app-only]\n' "$0" >&2
            exit 1
            ;;
        *)
            if [ "$POSITIONAL_SET" -eq 0 ]; then
                OUTPUT_DIR="$ARG"
                POSITIONAL_SET=1
            else
                printf 'Usage: %s [output-dir] [--app-only]\n' "$0" >&2
                exit 1
            fi
            ;;
    esac
done
OUTPUT_DIR="${OUTPUT_DIR%/}"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$PROJECT_DIR/Packaging/Info.plist")"
TASK_BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/way2offer-package.XXXXXX")"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
cleanup() {
    local built_app="$TASK_BUILD_DIR/native/Build/Products/Release/Way2Offer.app"
    [ -d "$built_app" ] && "$LSREGISTER" -u "$built_app" >/dev/null 2>&1 || true
    rm -rf "$TASK_BUILD_DIR"
}
trap cleanup EXIT
mkdir -p "$OUTPUT_DIR"

# Native targets embed WidgetKit; local signing needs no certificate or account.
"$PROJECT_DIR/scripts/build-native-macos.sh" "$TASK_BUILD_DIR/native" --local
mkdir -p "$TASK_BUILD_DIR/stage"
ditto "$TASK_BUILD_DIR/native/Build/Products/Release/Way2Offer.app" "$TASK_BUILD_DIR/stage/Way2Offer.app"
codesign --verify --deep --strict "$TASK_BUILD_DIR/stage/Way2Offer.app"
if [ "$APP_ONLY" = '--app-only' ]; then
    rm -rf "$OUTPUT_DIR/Way2Offer.app"
    ditto "$TASK_BUILD_DIR/stage/Way2Offer.app" "$OUTPUT_DIR/Way2Offer.app"
    printf 'Application: %s\n' "$OUTPUT_DIR/Way2Offer.app"
    exit 0
fi
# Avoid leaving a stray .app next to the DMG, which causes duplicate LaunchServices entries.
if [ -e "$OUTPUT_DIR/Way2Offer.app" ]; then
    "$LSREGISTER" -u "$OUTPUT_DIR/Way2Offer.app" >/dev/null 2>&1 || true
    rm -rf "$OUTPUT_DIR/Way2Offer.app"
fi
ln -s /Applications "$TASK_BUILD_DIR/stage/Applications"
hdiutil create -volname Way2Offer -srcfolder "$TASK_BUILD_DIR/stage" \
    -format UDZO -ov "$OUTPUT_DIR/Way2Offer-$VERSION.dmg"
hdiutil verify "$OUTPUT_DIR/Way2Offer-$VERSION.dmg"
shasum -a 256 "$OUTPUT_DIR/Way2Offer-$VERSION.dmg"
printf 'Installer: %s\n' "$OUTPUT_DIR/Way2Offer-$VERSION.dmg"
