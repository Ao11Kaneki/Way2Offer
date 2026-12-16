#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TASK_DERIVED_DATA="/tmp/Way2Offer-native-build"
TASK_MODE="--local"
POSITIONAL_SET=0
for ARG in "$@"; do
    case "$ARG" in
        --local|--unsigned)
            TASK_MODE="$ARG"
            ;;
        -*)
            printf '%s\n' 'Usage: build-native-macos.sh [derived-data-path] [--local|--unsigned]' >&2
            exit 1
            ;;
        *)
            if [ "$POSITIONAL_SET" -eq 0 ]; then
                TASK_DERIVED_DATA="$ARG"
                POSITIONAL_SET=1
            else
                printf '%s\n' 'Usage: build-native-macos.sh [derived-data-path] [--local|--unsigned]' >&2
                exit 1
            fi
            ;;
    esac
done
# Strip Python bytecode and Finder metadata before bundling resources into the .app.
find "$PROJECT_DIR/Sources/Way2Offer/Resources" \( -name "__pycache__" -o -name "*.pyc" -o -name ".DS_Store" \) -exec rm -rf {} + 2>/dev/null || true
python3 -B "$PROJECT_DIR/scripts/generate-xcode-project.py"

HELPER_STAGE="$(mktemp -d "${TMPDIR:-/tmp}/way2offer-helper.XXXXXX")"
trap 'rm -rf "$HELPER_STAGE"' EXIT
build_universal_sync_helper() {
    local backend_dir="$PROJECT_DIR/../web/backend"
    local out_bin="$HELPER_STAGE/way2offer-sync-helper"
    (
        cd "$backend_dir"
        CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -trimpath -ldflags="-s -w" -o "$HELPER_STAGE/helper-arm64" ./cmd/way2offer-sync-helper
        CGO_ENABLED=0 GOOS=darwin GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o "$HELPER_STAGE/helper-amd64" ./cmd/way2offer-sync-helper
    )
    lipo -create -output "$out_bin" "$HELPER_STAGE/helper-arm64" "$HELPER_STAGE/helper-amd64"
    chmod 755 "$out_bin"
}
embed_sync_helper() {
    local app_path="$1"
    mkdir -p "$app_path/Contents/Helpers"
    cp "$HELPER_STAGE/way2offer-sync-helper" "$app_path/Contents/Helpers/way2offer-sync-helper"
    chmod 755 "$app_path/Contents/Helpers/way2offer-sync-helper"
}
build_universal_sync_helper

# Unsigned builds compile and embed the real extension. The default local build
# signs both targets without a certificate; desktop loading still needs testing.
if [ "$TASK_MODE" = "--unsigned" ]; then
    xcodebuild -project "$PROJECT_DIR/Way2Offer.xcodeproj" -scheme Way2Offer \
        -configuration Release -destination 'generic/platform=macOS' \
        -derivedDataPath "$TASK_DERIVED_DATA" ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
        CODE_SIGNING_ALLOWED=NO build
    embed_sync_helper "$TASK_DERIVED_DATA/Build/Products/Release/Way2Offer.app"
elif [ "$TASK_MODE" = "--local" ]; then
    SIGN_IDENTITY="${WAY2OFFER_SIGN_IDENTITY:-}"
    if [ -z "$SIGN_IDENTITY" ]; then
        if security find-certificate -c "Way2Offer Local Sign" >/dev/null 2>&1; then
            SIGN_IDENTITY="Way2Offer Local Sign"
        else
            SIGN_IDENTITY="-"
        fi
    fi
    xcodebuild -project "$PROJECT_DIR/Way2Offer.xcodeproj" -scheme Way2Offer \
        -configuration Release -destination 'generic/platform=macOS' \
        -derivedDataPath "$TASK_DERIVED_DATA" ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
        CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGN_IDENTITY" DEVELOPMENT_TEAM='' build
    APP_BUNDLE="$TASK_DERIVED_DATA/Build/Products/Release/Way2Offer.app"
    embed_sync_helper "$APP_BUNDLE"
    codesign --force --options runtime --timestamp=none --identifier "app.way2offer.mac.sync-helper" \
        --sign "$SIGN_IDENTITY" "$APP_BUNDLE/Contents/Helpers/way2offer-sync-helper"
    codesign --force --options runtime --timestamp=none --entitlements "$PROJECT_DIR/Packaging/App.entitlements" \
        --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
    codesign --verify --deep --strict "$APP_BUNDLE"
else
    printf '%s\n' 'Usage: build-native-macos.sh [derived-data-path] [--local|--unsigned]' >&2
    exit 1
fi
printf 'Native app with WidgetKit extension: %s\n' "$TASK_DERIVED_DATA/Build/Products/Release/Way2Offer.app"
