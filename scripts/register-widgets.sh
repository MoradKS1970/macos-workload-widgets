#!/bin/bash
# Makes macOS use the widget extension inside /Applications/WorkloadMonitor.app.
#
# Every build (Xcode's DerivedData, this repo's build/ folder) registers its own copy of
# WorkloadWidgets.appex. When several are registered, WidgetKit may keep running an older one,
# which can't read the snapshot the new app writes, so the widgets show "Waiting for data".
# This unregisters every other copy, registers the installed one, and restarts the widget host.
set -u
APP=/Applications/WorkloadMonitor.app
APPEX="$APP/Contents/PlugIns/WorkloadWidgets.appex"
ID=com.moradks.WorkloadMonitor.Widgets
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

[ -d "$APPEX" ] || { echo "No $APPEX: run make install first."; exit 1; }

pluginkit -mAvvv -i "$ID" 2>/dev/null | sed -n 's/^ *Path = //p' | while read -r path; do
  if [ "$path" != "$APPEX" ]; then
    echo "unregistering old copy: $path"
    pluginkit -r "$path" 2>/dev/null || true
    app="${path%/Contents/PlugIns/*}"
    [ -d "$app" ] && "$LSREGISTER" -u "$app" 2>/dev/null || true
  fi
done

"$LSREGISTER" -f "$APP"
pluginkit -a "$APPEX"
pluginkit -e use -i "$ID" 2>/dev/null || true

# Restart the widget host so it loads the new extension (it starts again by itself).
killall chronod 2>/dev/null || true
killall NotificationCenter 2>/dev/null || true   # hosts the desktop widgets and the gallery
echo "Registered: $APPEX"
pluginkit -mAvvv -i "$ID" 2>/dev/null | grep -E 'Path|Version' | sed 's/^ */  /'
