#!/bin/bash
# Checks that a built WorkloadMonitor.app has the collector, its launchd plist and the widget
# extension in the places SMAppService and WidgetKit expect, and prints the signing details.
# Usage: scripts/verify-bundle.sh path/to/WorkloadMonitor.app [--unsigned]
set -u
APP="${1:?usage: $0 path/to/WorkloadMonitor.app [--unsigned]}"
UNSIGNED="${2:-}"
fail=0

check() {
  if [ -e "$APP/$1" ]; then echo "ok    $1"; else echo "MISSING $1"; fail=1; fi
}

check Contents/MacOS/WorkloadMonitor
check Contents/MacOS/WorkloadCollector
check Contents/Library/LaunchDaemons/com.moradks.WorkloadMonitor.Collector.plist
check Contents/PlugIns/WorkloadWidgets.appex
check Contents/PlugIns/WorkloadWidgets.appex/Contents/MacOS/WorkloadWidgets
check Contents/Resources/Assets.car
check Contents/Resources/AppIcon.icns
check Contents/PlugIns/WorkloadWidgets.appex/Contents/Resources/Assets.car

icon=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$APP/Contents/Info.plist" 2>/dev/null)
[ "$icon" = "AppIcon" ] && echo "ok    CFBundleIconName AppIcon" || { echo "BAD   CFBundleIconName '${icon}'"; fail=1; }
for plist in "$APP/Contents/Info.plist" "$APP/Contents/PlugIns/WorkloadWidgets.appex/Contents/Info.plist"; do
  echo "info  $(basename "$(dirname "$(dirname "$plist")")") version $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist") ($(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist"))"
done

plist="$APP/Contents/Library/LaunchDaemons/com.moradks.WorkloadMonitor.Collector.plist"
if [ -e "$plist" ]; then
  plutil -lint "$plist" >/dev/null && echo "ok    launchd plist is valid" || fail=1
  prog=$(/usr/libexec/PlistBuddy -c 'Print :BundleProgram' "$plist")
  [ -x "$APP/$prog" ] && echo "ok    BundleProgram $prog is executable" || { echo "BAD   BundleProgram $prog"; fail=1; }
fi

group=$(/usr/libexec/PlistBuddy -c 'Print :WMAppGroupIdentifier' "$APP/Contents/Info.plist" 2>/dev/null)
echo "info  App Group: ${group:-<none>}"

if [ "$UNSIGNED" != "--unsigned" ]; then
  for code in "$APP" "$APP/Contents/MacOS/WorkloadCollector" "$APP/Contents/PlugIns/WorkloadWidgets.appex"; do
    echo "---- $(basename "$code")"
    codesign -dv "$code" 2>&1 | grep -E '^(Identifier|TeamIdentifier|Signature)=' || true
    codesign -d --entitlements - "$code" 2>/dev/null | grep -A3 -E 'application-groups|app-sandbox' || true
  done
  codesign --verify --deep --strict "$APP" && echo "ok    codesign --verify" || { echo "BAD   codesign --verify"; fail=1; }
fi

exit $fail
