#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_APP="/Applications/Way2Offer.app"
OPEN_AFTER=1

while [ "$#" -gt 0 ]; do
    case "$1" in
        --no-open)
            OPEN_AFTER=0
            ;;
        --target)
            shift
            TARGET_APP="${1:?Missing path after --target}"
            ;;
        *)
            printf 'Usage: %s [--target /Applications/Way2Offer.app] [--no-open]\n' "$0" >&2
            exit 1
            ;;
    esac
    shift
done

TARGET_APP="${TARGET_APP%/}"
if [ -z "$TARGET_APP" ] || [ "$TARGET_APP" = "/" ]; then
    printf 'Refusing unsafe target path: %s\n' "$TARGET_APP" >&2
    exit 1
fi

APP_ID="app.way2offer.mac"
WIDGET_ID="app.way2offer.mac.widgets"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/way2offer-rebuild.XXXXXX")"
STAGED_APP="${TARGET_APP}.staging.$$"

cleanup() {
    local built_app="$BUILD_DIR/Build/Products/Release/Way2Offer.app"
    if [ -d "$built_app" ]; then
        "$LSREGISTER" -u "$built_app" >/dev/null 2>&1 || true
    fi
    rm -rf "$STAGED_APP" "$BUILD_DIR"
}
trap cleanup EXIT

"$PROJECT_DIR/scripts/build-native-macos.sh" "$BUILD_DIR" --local
BUILT_APP="$BUILD_DIR/Build/Products/Release/Way2Offer.app"
codesign --verify --deep --strict "$BUILT_APP"

# Quit running Way2Offer cleanly before replacing the bundle.
if /usr/bin/pgrep -x Way2Offer >/dev/null 2>&1; then
    /usr/bin/osascript -e "tell application id \"$APP_ID\" to quit" >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do
        /usr/bin/pgrep -x Way2Offer >/dev/null 2>&1 || break
        sleep 0.25
    done
    /usr/bin/pkill -TERM -x Way2Offer >/dev/null 2>&1 || true
fi
/usr/bin/pkill -TERM -x Way2OfferWidgets >/dev/null 2>&1 || true

# Stage next to target first so a failed copy never leaves the user without an app.
mkdir -p "$(dirname "$TARGET_APP")"
rm -rf "$STAGED_APP"
ditto "$BUILT_APP" "$STAGED_APP"
codesign --verify --deep --strict "$STAGED_APP"
rm -rf "$TARGET_APP"
mv "$STAGED_APP" "$TARGET_APP"

# Remove common stray copies that cause duplicate entries in Spotlight / LaunchServices.
for STRAY in \
    "/tmp/Way2Offer-native-build" \
    "$HOME/Applications/Way2Offer.app" \
    "$PROJECT_DIR/dist/Way2Offer.app"
do
    if [ -e "$STRAY" ] && [ "$STRAY" != "$TARGET_APP" ]; then
        if [ -d "$STRAY/Contents" ]; then
            "$LSREGISTER" -u "$STRAY" >/dev/null 2>&1 || true
        elif [ -d "$STRAY/Build/Products/Release/Way2Offer.app" ]; then
            "$LSREGISTER" -u "$STRAY/Build/Products/Release/Way2Offer.app" >/dev/null 2>&1 || true
        fi
        rm -rf "$STRAY"
    fi
done

# Unregister any remaining stale LaunchServices / WidgetKit entries pointing elsewhere.
TARGET_EXTENSION="$TARGET_APP/Contents/PlugIns/Way2OfferWidgets.appex"
while IFS= read -r OLD_EXT; do
    if [ -n "$OLD_EXT" ] && [ "$OLD_EXT" != "$TARGET_EXTENSION" ]; then
        /usr/bin/pluginkit -r "$OLD_EXT" >/dev/null 2>&1 || true
        OLD_APP="${OLD_EXT%/Contents/PlugIns/*}"
        [ -d "$OLD_APP" ] && "$LSREGISTER" -u "$OLD_APP" >/dev/null 2>&1 || true
    fi
done < <(/usr/bin/pluginkit -m -A -D -v -i "$WIDGET_ID" 2>/dev/null | /usr/bin/sed -n 's/.*\t\(\/.*\.appex\)$/\1/p')

while IFS= read -r OLD_APP; do
    if [ -n "$OLD_APP" ] && [ "$OLD_APP" != "$TARGET_APP" ]; then
        "$LSREGISTER" -u "$OLD_APP" >/dev/null 2>&1 || true
    fi
done < <(
    "$LSREGISTER" -dump 2>/dev/null | /usr/bin/awk -v app_id="$APP_ID" '
        /^[-]+$/ { path="" }
        /^path:[[:space:]]/ { path=$0; sub(/^path:[[:space:]]*/, "", path); sub(/[[:space:]]+\(0x[0-9a-f]+\).*/, "", path) }
        /^identifier:[[:space:]]/ && $2 == app_id && path != "" { print path }
    '
)

"$LSREGISTER" -f "$TARGET_APP"
[ -d "$TARGET_EXTENSION" ] && /usr/bin/pluginkit -a "$TARGET_EXTENSION" >/dev/null 2>&1 || true

if [ "$OPEN_AFTER" -eq 1 ]; then
    /usr/bin/open "$TARGET_APP"
fi
printf 'Updated local app: %s\n' "$TARGET_APP"
