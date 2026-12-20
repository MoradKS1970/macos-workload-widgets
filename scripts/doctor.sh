#!/bin/bash
# Prints what's needed to tell why the widgets show no data. Run it and paste the output:
#   scripts/doctor.sh
# Changes nothing. Read-only checks of the app, the collector, the widget extension and the snapshot.
set -u
APP=/Applications/WorkloadMonitor.app
WIDGET_ID=com.moradks.WorkloadMonitor.Widgets
LABEL=com.moradks.WorkloadMonitor.Collector

section() { printf '\n== %s\n' "$1"; }

section "Installed app"
if [ -d "$APP" ]; then
  /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null | sed 's/^/version /'
  stat -f 'modified %Sm' "$APP/Contents/MacOS/WorkloadMonitor"
  echo "icon: CFBundleIconName=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$APP/Contents/Info.plist" 2>/dev/null || echo '<missing>') | $(ls "$APP/Contents/Resources" | tr '\n' ' ')"
  group=$(/usr/libexec/PlistBuddy -c 'Print :WMAppGroupIdentifier' "$APP/Contents/Info.plist" 2>/dev/null)
  echo "App Group in Info.plist: ${group:-<missing>}"
  for code in "$APP" "$APP/Contents/PlugIns/WorkloadWidgets.appex"; do
    echo "-- $(basename "$code")"
    codesign -dv "$code" 2>&1 | grep -E '^(TeamIdentifier|Signature)='
    codesign -d --entitlements - --xml "$code" 2>/dev/null | plutil -p - 2>/dev/null | grep -A2 application-groups
  done
else
  echo "MISSING: $APP"
fi

section "Tools"
xcode-select -p
xcodebuild -version 2>/dev/null | head -1
xcodegen --version 2>/dev/null
sw_vers -productVersion

section "Running app processes"
pgrep -fl WorkloadMonitor.app/Contents/MacOS/WorkloadMonitor || echo "WorkloadMonitor is NOT running"

section "Registered widget extensions (more than one Path = a stale copy)"
pluginkit -mAvvv -i "$WIDGET_ID" 2>/dev/null | grep -E 'Path|Version|Timestamp' | sed 's/^ */  /'
pgrep -fl WorkloadWidgets.appex || echo "(no widget extension process right now; normal between refreshes)"

section "Snapshot in the App Group"
found=0
for dir in "$HOME"/Library/Group\ Containers/*com.moradks.WorkloadMonitor; do
  [ -d "$dir" ] || continue
  found=1
  f="$dir/snapshot.json"
  echo "$dir"
  if [ -f "$f" ]; then
    stat -f '  snapshot.json modified %Sm, %z bytes' "$f"
    python3 -c 'import json,sys,time; d=json.load(open(sys.argv[1])); print("  schemaVersion", d.get("schemaVersion"), "| sampled", int(time.time()-d.get("sampledAt",0)), "s ago | users", [u.get("name") for u in d.get("users",[])])' "$f" 2>/dev/null \
      || grep -o '"schemaVersion":[0-9]*' "$f"
  else
    echo "  no snapshot.json"
  fi
done
[ $found = 1 ] || echo "No App Group container found"

section "Collector"
launchctl print system/$LABEL 2>/dev/null | grep -E 'state|program|last exit' | sed 's/^\t*/  /' || echo "collector job not loaded"
tail -n 5 /Library/Logs/WorkloadCollector.log 2>/dev/null
