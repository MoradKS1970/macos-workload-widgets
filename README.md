# macos-workload-widgets

macOS desktop widgets (WidgetKit) showing CPU, memory, disk and network load on a Mac mini, broken down by user session: the console user, the headless agent-harness user, and system.

Status: **design phase**. No implementation yet.

- [docs/metrics-proposal.md](docs/metrics-proposal.md): what to monitor, priorities, and how each metric is read on macOS
- [design/mockups/](design/mockups/): widget mockup sources (small, medium, large, per-user; light and dark)
- Live mockup canvas: https://claude.ai/artifact/Er2aA8rV3DqjhsyE1p32fN

Planned architecture: Swift. A root LaunchDaemon collector samples every 1–2 s (per-process usage summed by UID), a menu bar host app reads it over XPC and writes snapshots to an App Group, and WidgetKit widgets render them.
