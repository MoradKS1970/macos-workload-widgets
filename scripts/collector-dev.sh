#!/bin/bash
# Fallback for development: install the collector as a classic LaunchDaemon (no SMAppService),
# e.g. when SMAppService refuses an ad-hoc signed build. Needs sudo.
#   scripts/collector-dev.sh install path/to/WorkloadMonitor.app
#   scripts/collector-dev.sh uninstall
#   scripts/collector-dev.sh log
set -euo pipefail
LABEL=com.moradks.WorkloadMonitor.Collector
BIN=/Library/PrivilegedHelperTools/$LABEL
PLIST=/Library/LaunchDaemons/$LABEL.plist
LOG=/Library/Logs/WorkloadCollector.log

case "${1:-}" in
  install)
    APP="${2:?path to WorkloadMonitor.app}"
    sudo launchctl bootout system/$LABEL 2>/dev/null || true
    sudo mkdir -p /Library/PrivilegedHelperTools
    sudo cp "$APP/Contents/MacOS/WorkloadCollector" "$BIN"
    sudo chown root:wheel "$BIN"
    sudo chmod 755 "$BIN"
    sudo tee "$PLIST" >/dev/null <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>Program</key><string>$BIN</string>
  <key>MachServices</key><dict><key>$LABEL</key><true/></dict>
  <key>ProcessType</key><string>Adaptive</string>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
EOF
    sudo chown root:wheel "$PLIST"
    sudo chmod 644 "$PLIST"
    sudo launchctl bootstrap system "$PLIST"
    echo "Installed. launchd starts the collector when the app connects."
    ;;
  uninstall)
    sudo launchctl bootout system/$LABEL 2>/dev/null || true
    sudo rm -f "$PLIST" "$BIN"
    echo "Removed."
    ;;
  log)
    tail -n 50 -f "$LOG"
    ;;
  *)
    echo "usage: $0 install path/to/WorkloadMonitor.app | uninstall | log"; exit 1 ;;
esac
