# What to monitor: proposal

Target: a Mac (built and tested on a Mac mini with macOS 26+) with one console user, an optional headless account that runs an agent harness or CI jobs, any other login accounts, plus system/root.
Collector: root LaunchDaemon sampling every 1–2 s, served over XPC to a menu bar host app, which writes snapshots and a rolling history to an App Group for WidgetKit.

Every metric below is attributed to one of three buckets wherever macOS allows it: **you** (the console user), **Harness**, **System** (root, `_`-prefixed service accounts, kernel). Same three colours everywhere: blue, orange, grey.

## Priority 1: MVP (all feasible from a root daemon with public or long-stable APIs)

| Metric | What the widget shows | Source on macOS | Per user? |
|---|---|---|---|
| CPU total | % busy, 15-min history | `host_processor_info` (per-core ticks) | Yes: sum `proc_pid_rusage` user+system time deltas by UID |
| CPU P vs E cores | P-core % / E-core % | per-core ticks + `hw.perflevel0/1.logicalcpu` sysctls | No (whole machine) |
| Load average | 1 / 5 / 15 min | `getloadavg()` | No |
| Memory used | used / total, split by user | `host_statistics64` (`vm_statistics64`) | Yes: `ri_phys_footprint` from `proc_pid_rusage`, summed by UID |
| Memory pressure | Normal / Warning / Critical dot | `kern.memorystatus_vm_pressure_level` sysctl or a `DispatchSource` memory-pressure source | No |
| Swap & compressed | GB swapped, GB compressed | `vm.swapusage` sysctl, `compressor_page_count` | No |
| Disk I/O | read / write MB/s | IOKit `IOBlockStorageDriver` statistics | Yes: `ri_diskio_bytesread/written` by UID |
| Disk space | free of total, incl. purgeable | `URLResourceKey.volumeAvailableCapacityForImportantUsage` / `statfs` | No (per-user home sizes are too costly to scan often) |
| Network throughput | down / up MB/s, history | `sysctl NET_RT_IFLIST2` → `if_data64` (64-bit counters; `getifaddrs` 32-bit counters wrap) | No in MVP (see P3) |
| Top processes | top 5–7 by CPU, with owner colour and memory | `proc_listallpids` + `proc_pid_rusage` + `proc_pidpath` | Yes (owner shown) |
| Uptime & process count | “up 12d 4h”, processes/threads | `kern.boottime`, `proc_listallpids`, `PROC_PIDTASKINFO` | Process count per user: yes |

## Priority 2: very useful for an agent workhorse

| Metric | Why | Source / feasibility |
|---|---|---|
| **Harness counters**: agent sessions, build processes, oldest running build | Tells you at a glance whether CI is idle, busy or stuck | Pattern match on the harness UID’s process tree (e.g. `claude`/`node`, `swift-build`, `xcodebuild`, `clang`, `cargo`), configurable list. Cheap; we already enumerate processes. |
| GPU utilisation | ML/agent workloads, Xcode previews | IOKit `IOAccelerator` → `PerformanceStatistics` → “Device Utilization %”. No root needed. Per-process GPU time is possible later via `IOAccelerator` client stats but is undocumented. |
| Thermal state | Is the mini throttling under sustained CI load? | `ProcessInfo.thermalState` (public: nominal / fair / serious / critical) |
| Power draw (W) | Cost and heat of the workload | `powermetrics` (root, ships with macOS) for CPU/GPU/ANE power. Run at a slow cadence (5–10 s) because it has its own cost. |
| Container / VM usage | Docker Desktop, Apple `container`, Tart, etc. all run as VM processes | Attribute the VM process to its owning user (already done by UID). Per-container detail via the Docker socket is P3. |

## Priority 3: later phases

| Metric | Notes |
|---|---|
| **Per-user / per-process network** | No public API. Options: parse `nettop -P -L 1 -x` from the root daemon (supported CLI, adds a process spawn), or the private `NetworkStatistics` framework (fragile across OS updates). Plan for phase 2/3 as agreed. |
| Fan RPM & temperatures | Only via SMC / IOHID private interfaces. Works today but can break on OS updates. Thermal state (P2) covers most of the need. |
| Neural Engine | `powermetrics` reports ANE power, which is the only practical proxy. |
| Per-container breakdown | Docker Engine API over the user’s socket; Apple `container` CLI. |
| API / network health | Latency to GitHub and the Anthropic API from the harness’s point of view: useful to tell “CI slow” from “network slow”. |
| Alerts | Notification when memory pressure is critical, disk < N GB, a build runs longer than N min, or thermal state ≥ serious. |

**Not applicable:** battery (Mac mini).

## Design notes that affect implementation

- **Widgets are snapshots.** WidgetKit refreshes on a budget, so every widget shows the sample time (e.g. “22:05”). History (sparklines, the 15-min CPU chart) comes from the rolling history the host app writes to the App Group, so a widget that refreshes every few minutes still shows a continuous chart. The menu bar popover is the live, 1–2 s view.
- **Rendering modes.** Recent macOS versions dim or tint desktop widgets when they’re not in focus (vibrant / accented / clear-glass styles). The designs rely on lightness, not just hue, for user colours, and keep all numbers in label colours so they read in those modes. Will verify on 27.2.1 when building.
- **Per-user attribution is by UID.** A process that the harness launches via `sudo` or a root helper counts as System. We can add a “parent session” heuristic later if that matters.
- **Sampling cost.** Enumerating ~900 processes every 2 s with `proc_pid_rusage` is cheap (well under 1% of one core). `powermetrics` and `nettop` run at slower cadences.
- **Signing.** Without a paid Apple Developer account the app can be built and run locally with a free “Personal Team” signing identity, but App Group entitlements and a privileged LaunchDaemon (`SMAppService.daemon`) want proper signing. Getting the developer account before the implementation phase avoids a detour.

## Widget family (see mockups)

| Size | Variants |
|---|---|
| Small | CPU (ring split by user), Memory (pressure + split), Disk (free + I/O split), Network (down/up + sparkline), Who’s busy (per-user CPU ranking) |
| Medium | Load overview (4 columns with sparklines), By user (table of CPU / Mem / Disk / Procs) |
| Large | Workload (CPU history stacked by user, memory, disk, network, GPU/thermal/power chips), Activity (harness counters + top processes) |
| Per-user | Sessions (large, one card per user), Pinned user (medium, configurable via Edit Widget: user, primary metric, history length, harness counters) |
