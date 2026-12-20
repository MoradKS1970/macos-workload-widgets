# macos-workload-widgets

macOS desktop widgets (WidgetKit) showing CPU, memory, disk and network load on a Mac mini, broken down by user session: the console user, the headless agent-harness user, and system.

Status: **in progress**: large, medium and small widgets, the menu bar host app and the root collector. The per-user widgets (Sessions, Pinned user) come next.

- [docs/building.md](docs/building.md): build, install, signing without a paid developer account, troubleshooting
- [docs/metrics-proposal.md](docs/metrics-proposal.md): what to monitor, priorities, and how each metric is read on macOS
- [design/mockups/](design/mockups/): widget mockup sources (small, medium, large, per-user; light and dark)
- Live mockup canvas: https://claude.ai/artifact/Er2aA8rV3DqjhsyE1p32fN

## Quick start (on the Mac)

```sh
brew install xcodegen
cp Config/Signing.local.xcconfig.example Config/Signing.local.xcconfig   # set your Team ID
make install
```

Then menu bar gauge > Install collector…, approve it in System Settings, and add the widgets.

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
