# macos-workload-widgets

macOS desktop widgets (WidgetKit) showing CPU, memory, disk and network load on a Mac, broken down by user: you (the console user), an optional headless account that runs an agent harness or CI jobs, any other login accounts, and system.

Status: **in progress**: large, medium and small widgets, the menu bar host app and the root collector. The per-user widgets (Sessions, Pinned user) come next.

- [docs/building.md](docs/building.md): build, install, signing without a paid developer account, troubleshooting
- [docs/metrics-proposal.md](docs/metrics-proposal.md): what to monitor, priorities, and how each metric is read on macOS
- [design/mockups/](design/mockups/): widget mockup sources (small, medium, large, per-user; light and dark)

## Build it yourself

You need a Mac with macOS 14 or later and a free Apple ID. No paid Apple Developer account is needed to build and run it on your own Mac.

1. **Install Xcode** 26 or later from the App Store, open it once to finish setup, then select it (not only the Command Line Tools):
   ```sh
   sudo xcode-select -s /Applications/Xcode.app
   ```
2. **Install XcodeGen** (the Xcode project is generated from `project.yml`):
   ```sh
   brew install xcodegen
   ```
3. **Sign in with your Apple ID** in Xcode > Settings > Accounts. That gives you a free *Personal Team*. In the same pane, Manage Certificates > + > *Apple Development* if you don't have that certificate yet.
4. **Set your Team ID** in a local, git-ignored config:
   ```sh
   cp Config/Signing.local.xcconfig.example Config/Signing.local.xcconfig
   security find-identity -v -p codesigning    # "Apple Development: … (ABCDE12345)": the part in brackets is your Team ID
   ```
   Then edit `Config/Signing.local.xcconfig` and set `WM_DEVELOPMENT_TEAM = <your Team ID>`.
5. **Build and install**:
   ```sh
   make install
   ```
   This builds a Release build, copies `WorkloadMonitor.app` to `/Applications` and opens it. A gauge appears in the menu bar.
6. **Approve the collector**: click the gauge > *Install collector…*, then allow *WorkloadMonitor* in System Settings > General > Login Items & Extensions (admin password). The collector is a small root daemon that reads per-process usage; within a few seconds the popover shows live numbers.
7. **Add the widgets**: right-click the desktop > Edit Widgets, search for "Workload" and add the sizes you want.
8. Optional: Settings… > *Open Workload Monitor at login*, so the widgets keep getting data after a restart.

If something doesn't show up (no data, old widgets, missing collector), run `make doctor`: it prints a read-only report of the app, the collector, the registered widget extension and the snapshot file. After `git pull`, run `make install` again. More detail, signing options and troubleshooting: [docs/building.md](docs/building.md).

## Layout

```
project.yml              XcodeGen spec (the .xcodeproj is generated)
Config/                  signing settings
WorkloadKit/             shared Swift package: model, per-user aggregation, history, formatting (+ tests)
Collector/               root LaunchDaemon: samplers, XPC service, launchd plist
App/                     menu bar host app: XPC client, history, App Group snapshot, SMAppService
SharedUI/                SwiftUI layouts of the widgets, used by the widgets and the popover
Widgets/                 WidgetKit extension
scripts/                 bundle verification, manual collector install, app icon generator
```

Architecture: a root LaunchDaemon collector samples on demand (per-process usage summed by UID), a menu bar host app reads it over XPC every 2 s and writes snapshots with a rolling history to an App Group, and WidgetKit widgets render them.
