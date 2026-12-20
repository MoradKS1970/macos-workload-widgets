# Building and running

Widgets (all from the approved mockups):

| Size | Widgets |
|---|---|
| Large | *Workload* (whole machine, 15 minutes of CPU history stacked by user), *Activity* (harness counters and top processes) |
| Medium | *Load overview* (CPU, memory, disk, network with sparklines), *By user* (CPU / memory / disk / processes per user) |
| Small | *CPU* (ring split by user), *Memory*, *Disk*, *Network* (15-minute sparkline), *Who's busy* |

The per-user designs (Sessions, Pinned user) come next.

## What gets built

| Piece | Target | What it does |
|---|---|---|
| `WorkloadCollector` | command-line tool, root LaunchDaemon | Samples CPU ticks, memory, disk, network, GPU, thermal state, `powermetrics` power, and every process (`proc_pid_rusage`) on demand, at most once a second. Serves JSON over a read-only XPC Mach service. Exits after 5 idle minutes; launchd starts it again on the next request. |
| `WorkloadMonitor.app` | menu bar app (`LSUIElement`) | Polls the collector every 2 s, sums processes by user (you, harness, system), keeps 15 min of CPU history, writes `snapshot.json` to the App Group every 10 s and asks WidgetKit to reload about once a minute. The menu bar popover shows both large layouts live. Registers the collector with `SMAppService`. |
| `WorkloadWidgets.appex` | WidgetKit extension | Draws the large, medium and small widgets from `snapshot.json`. |
| `WorkloadKit` | local Swift package | Shared model, per-user aggregation, CPU history, formatting. Unit-tested, also on Linux. |

Bundle layout that `SMAppService` needs (checked by `make verify` and CI):

```
WorkloadMonitor.app/Contents/MacOS/WorkloadCollector
WorkloadMonitor.app/Contents/Library/LaunchDaemons/com.moradks.WorkloadMonitor.Collector.plist
WorkloadMonitor.app/Contents/PlugIns/WorkloadWidgets.appex
```

## Prerequisites

- Xcode 26 or later (the app icon is an Icon Composer `.icon`; Swift 5 language mode, deployment target macOS 14).
- Full Xcode selected (`sudo xcode-select -s /Applications/Xcode.app`), not only the Command Line Tools.
- XcodeGen 2.45.1 or later: `brew install xcodegen`. The Xcode project is generated from `project.yml` and not committed.
- An Apple ID added in Xcode > Settings > Accounts. The free **Personal Team** is enough for local use. In the same pane, Manage Certificates > + > *Apple Development* if you don't have that certificate yet.

## Build and install

```sh
cp Config/Signing.local.xcconfig.example Config/Signing.local.xcconfig
# edit it: WM_DEVELOPMENT_TEAM = <your Team ID>
#   security find-identity -v -p codesigning   shows it in brackets: "Apple Development: … (ABCDE12345)"

make install      # generates the project, builds Release, copies the app to /Applications and opens it
```

Or `make project` and open `WorkloadWidgets.xcodeproj` in Xcode, scheme *WorkloadMonitor*.

Then:

1. Click the gauge in the menu bar > **Install collector…**. macOS asks for approval: System Settings > General > Login Items & Extensions > allow *WorkloadMonitor* in the background (admin password). Within a few seconds the popover shows live numbers.
2. Right-click the desktop > Edit Widgets > search "Workload" and add the ones you want (large, medium and small).
3. Optional: Settings… > *Open Workload Monitor at login*, so the widgets keep getting data after a restart.

Install from `/Applications`: `SMAppService` remembers where the app was when you registered the collector. If you move or rebuild into a different place, uninstall the collector in Settings and install it again.

## Signing without a paid Apple Developer account

| Setup | Collector (root daemon) | Menu bar app | Widgets |
|---|---|---|---|
| **Personal Team** (free Apple ID), default | Works via `SMAppService`; only the menu bar app signed by your team may connect | Works | Works: the App Group is team-prefixed (`TEAMID.com.moradks.WorkloadMonitor`), which macOS accepts without a provisioning profile |
| **Ad-hoc** (`make adhoc`, no Apple ID) | Works via `scripts/collector-dev.sh install` if `SMAppService` refuses it; clients are checked by bundle identifier only | Works | Probably no data: without a team the App Group container is not shared reliably, and the popover warns about it |

Signing is manual (`Apple Development` certificate, no provisioning profile), because nothing uses a restricted entitlement. If Xcode still asks for a profile on your Xcode version, switch `WM_CODE_SIGN_STYLE = Automatic` in your local xcconfig.

What will need the paid account later:

- **Developer ID signing and notarization**, to run the app on another Mac or hand it to someone without Gatekeeper warnings. Builds signed by a Personal Team only run on Macs where that Apple ID's certificate is trusted (your own Mac).
- Personal Team signing has tighter limits than a paid team (shorter-lived certificates and profiles). If the app or widget stops launching after a while, rebuild with `make install`.
- A `group.`-style App Group or iCloud sync, if we ever want them (not needed now).

## Troubleshooting

- **Popover says "Collector not reachable"**: check `DaemonManager` status in the popover. `launchctl print system/com.moradks.WorkloadMonitor.Collector` shows the job; the collector logs to `/Library/Logs/WorkloadCollector.log` (`scripts/collector-dev.sh log`).
- **"Waiting for approval"**: System Settings > General > Login Items & Extensions.
- **Widgets show no data after an update**: run `make doctor` (read-only checks). Usually an older copy of the widget extension is still registered (from an Xcode Debug build or an earlier build folder) and can't read the new snapshot format; the widget then says *Widget out of date*. `make install` now fixes this by running `scripts/register-widgets.sh`, which unregisters other copies and restarts the widget host. If it persists, remove the widget and add it again.
- **Widgets show "Waiting for data"**: the popover shows an orange note if the App Group is unavailable (signing). Otherwise check that `~/Library/Group Containers/<TEAMID>.com.moradks.WorkloadMonitor/snapshot.json` is being updated.
- **Widgets update only every few minutes**: WidgetKit rate-limits reloads. The CPU chart still covers the full 15 minutes because the history travels in the snapshot; the popover is the live view.
- **Check the bundle and signatures**: `make verify`.
- **No app icon**: the app has an Icon Composer icon (`App/AppIcon.icon`, used on macOS 26 and later; needs Xcode 26+ and XcodeGen 2.45.1+) and a classic PNG set for older systems, both generated by `scripts/make-icon.py`. If Finder or the widget gallery still shows a blank icon after `make install`, macOS is showing a cached one: `touch /Applications/WorkloadMonitor.app && killall Dock Finder`; if that's not enough, `sudo rm -rf /Library/Caches/com.apple.iconservices.store` and log out and back in.

## Notes on the numbers

- Per-user attribution is by UID, one colour per login account: blue = you (the user running the menu bar app), orange = the harness account (picked in Settings > Users, or detected automatically as another account running an agent process), pink / mint / yellow / brown / teal = any other account such as a guest, grey = System (root, `_` service accounts and the kernel). Processes started with `sudo` count as System.
- Per-user CPU is the per-process CPU time summed by user, scaled so the three parts add up to the whole-machine figure from the CPU tick counters.
- Per-user memory is the summed physical footprint, capped at "Memory Used" (App + Wired + Compressed, as in Activity Monitor).
- Network counts physical `en*` interfaces only, so VPN tunnels and VM bridges are not double-counted. Per-user network is a later phase.
- Power is CPU + GPU + ANE power from `powermetrics`, read every 10 s; it is not wall power. An idle Mac mini SoC draws well under a watt, so it shows one decimal below 10 W.
- Activity counters (Settings > Activity counters): agent sessions and builds count harness-user process trees matching the configured names (outermost process only); container VMs count Virtualization.framework, QEMU, vfkit and krunkit processes of any user.
