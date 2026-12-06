#!/bin/bash
set -euo pipefail

# Re-register only Way2Offer; never reset the global LaunchServices database
# or delete WidgetKit containers / the user's task data.
TASK_APP="${1:-/Applications/Way2Offer.app}"
TASK_APP="${TASK_APP%/}"
if [ ! -f "$TASK_APP/Contents/Info.plist" ]; then
    printf 'Way2Offer.app not found at: %s\n' "$TASK_APP" >&2
    exit 1
fi
TASK_EXTENSION="$TASK_APP/Contents/PlugIns/Way2OfferWidgets.appex"
if [ ! -f "$TASK_EXTENSION/Contents/Info.plist" ]; then
    printf 'Way2OfferWidgets.appex missing inside: %s\n' "$TASK_APP" >&2
    exit 1
fi
TASK_LSREGISTER='/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
TASK_APP_ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$TASK_APP/Contents/Info.plist")"
TASK_WIDGET_ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$TASK_EXTENSION/Contents/Info.plist")"
TASK_APP_BUILD="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$TASK_APP/Contents/Info.plist")"
TASK_WIDGET_BUILD="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$TASK_EXTENSION/Contents/Info.plist")"
if [ "$TASK_APP_ID" != 'app.way2offer.mac' ] || [ "$TASK_WIDGET_ID" != 'app.way2offer.mac.widgets' ] || [ "$TASK_APP_BUILD" != "$TASK_WIDGET_BUILD" ]; then
    printf '%s\n' 'Expected a complete Way2Offer application with matching app/widget build numbers.' >&2
    exit 1
fi
codesign --verify --deep --strict "$TASK_APP"
TASK_APP_ICON="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIconFile' "$TASK_APP/Contents/Info.plist")"
TASK_WIDGET_ICON="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIconFile' "$TASK_EXTENSION/Contents/Info.plist")"
if [ ! -f "$TASK_APP/Contents/Resources/$TASK_APP_ICON.icns" ] || [ ! -f "$TASK_EXTENSION/Contents/Resources/$TASK_WIDGET_ICON.icns" ]; then
    printf '%s\n' 'Missing app/widget icon resources; rebuild the complete application first.' >&2
    exit 1
fi

# Clean any stale registrations for Way2Offer.
while IFS= read -r TASK_OLD_EXTENSION; do
    if [ -n "$TASK_OLD_EXTENSION" ] && [ "$TASK_OLD_EXTENSION" != "$TASK_EXTENSION" ]; then
        /usr/bin/pluginkit -r "$TASK_OLD_EXTENSION" || true
        TASK_OLD_APP="${TASK_OLD_EXTENSION%/Contents/PlugIns/*}"
        if [ -f "$TASK_OLD_APP/Contents/Info.plist" ]; then
            "$TASK_LSREGISTER" -u "$TASK_OLD_APP" || true
        fi
    fi
done < <(/usr/bin/pluginkit -m -A -D -v -i "$TASK_WIDGET_ID" | /usr/bin/sed -n 's/.*\t\(\/.*\.appex\)$/\1/p')

while IFS= read -r TASK_OLD_APP; do
    if [ -n "$TASK_OLD_APP" ] && [ "$TASK_OLD_APP" != "$TASK_APP" ]; then
        "$TASK_LSREGISTER" -u "$TASK_OLD_APP" || true
    fi
done < <(
    "$TASK_LSREGISTER" -dump | /usr/bin/awk -v app_id="$TASK_APP_ID" '
        /^[-]+$/ { path="" }
        /^path:[[:space:]]/ { path=$0; sub(/^path:[[:space:]]*/, "", path); sub(/[[:space:]]+\(0x[0-9a-f]+\).*/, "", path) }
        /^identifier:[[:space:]]/ && $2 == app_id && path != "" { print path }
    '
)

/usr/bin/pkill -TERM -x Way2OfferWidgets || true
"$TASK_LSREGISTER" -f "$TASK_APP"
/usr/bin/pluginkit -a "$TASK_EXTENSION"
/usr/bin/pkill -TERM -x chronod || true
/usr/bin/pkill -TERM -x pkd || true
/usr/bin/pkill -TERM -x NotificationCenter || true
/usr/bin/open "$TASK_APP"
printf 'Way2Offer widgets re-registered for build %s: %s\n' "$TASK_APP_BUILD" "$TASK_APP"
printf '%s\n' 'Installed app opened to publish its snapshot. Reopen the widget gallery; WidgetKit controls refresh timing.'
