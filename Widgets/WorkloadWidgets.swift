import SwiftUI
import WidgetKit
import WorkloadKit

@main
struct WorkloadWidgetsBundle: WidgetBundle {
    var body: some Widget {
        // Large
        MachineWidget()
        ActivityWidget()
        // Medium
        OverviewWidget()
        ByUserWidget()
        // Small
        CPUWidget()
        MemoryWidget()
        DiskWidget()
        NetworkWidget()
        WhoWidget()
    }
}

struct SnapshotEntry: TimelineEntry {
    let date: Date
    /// Nil when the menu bar app has not written anything yet (or the App Group is unavailable).
    let snapshot: WidgetSnapshot?
    /// A snapshot exists but is from a different version of the app.
    var versionMismatch = false
}

/// Reads the snapshot the menu bar app writes to the App Group. The app also asks WidgetKit to reload
/// about once a minute; the timeline policy is the fallback if those reloads are throttled.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: SampleData.snapshot())
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        // The widget gallery shows the mockup values until real data exists.
        let real = SnapshotStore.appGroup()?.read()
        completion(SnapshotEntry(date: Date(), snapshot: real ?? (context.isPreview ? SampleData.snapshot() : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let store = SnapshotStore.appGroup()
        let snapshot = store?.read()
        let entry = SnapshotEntry(date: now, snapshot: snapshot,
                                  versionMismatch: snapshot == nil && (store?.hasUnreadableFile ?? false))
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(5 * 60))))
    }
}

/// Mockup padding instead of the system content margins, to fit the layouts.
struct WidgetContainer<Content: View>: View {
    var horizontalPadding: CGFloat = 16
    var verticalPadding: CGFloat = 14
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .containerBackground(.background, for: .widget)
    }
}

/// One static widget kind: a family, a title for the gallery, and a view of the snapshot.
private func snapshotConfiguration<V: View>(
    kind: String, name: String, description: String, family: WidgetFamily,
    @ViewBuilder content: @escaping (WidgetSnapshot, Date) -> V
) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
        WidgetContainer(horizontalPadding: family == .systemSmall ? 14 : 16) {
            if let snapshot = entry.snapshot {
                content(snapshot, entry.date)
            } else {
                NoDataView(title: name, compact: family == .systemSmall, versionMismatch: entry.versionMismatch)
            }
        }
    }
    .configurationDisplayName(name)
    .description(description)
    .supportedFamilies([family])
    .contentMarginsDisabled()
}

// MARK: - Large

struct MachineWidget: Widget {
    var body: some WidgetConfiguration {
        snapshotConfiguration(kind: WorkloadConstants.machineWidgetKind, name: "Workload",
                              description: "CPU history by user, memory, disk, network, GPU, thermal state and power.",
                              family: .systemLarge) { MachineLargeView(snapshot: $0, now: $1) }
    }
}

struct ActivityWidget: Widget {
    var body: some WidgetConfiguration {
        snapshotConfiguration(kind: WorkloadConstants.activityWidgetKind, name: "Activity",
                              description: "Agent sessions, running builds and VMs of the harness user, and the busiest processes.",
                              family: .systemLarge) { ActivityLargeView(snapshot: $0, now: $1) }
    }
}

// MARK: - Medium

struct OverviewWidget: Widget {
    var body: some WidgetConfiguration {
        snapshotConfiguration(kind: "WorkloadOverviewMedium", name: "Load overview",
                              description: "CPU, memory, disk and network at a glance, with 15 minutes of history.",
                              family: .systemMedium) { MediumOverviewView(snapshot: $0, now: $1) }
    }
}

struct ByUserWidget: Widget {
    var body: some WidgetConfiguration {
        snapshotConfiguration(kind: "WorkloadByUserMedium", name: "By user",
                              description: "CPU, memory, disk I/O and processes for each user.",
                              family: .systemMedium) { snapshot, _ in MediumByUserView(snapshot: snapshot) }
    }
}

// MARK: - Small

struct CPUWidget: Widget {
    var body: some WidgetConfiguration {
        snapshotConfiguration(kind: "WorkloadCPUSmall", name: "CPU",
                              description: "CPU load split by user.",
                              family: .systemSmall) { snapshot, _ in SmallCPUView(snapshot: snapshot) }
    }
}

struct MemoryWidget: Widget {
    var body: some WidgetConfiguration {
        snapshotConfiguration(kind: "WorkloadMemorySmall", name: "Memory",
                              description: "Memory used, split by user, with pressure, compression and swap.",
                              family: .systemSmall) { snapshot, _ in SmallMemoryView(snapshot: snapshot) }
    }
}

struct DiskWidget: Widget {
    var body: some WidgetConfiguration {
        snapshotConfiguration(kind: "WorkloadDiskSmall", name: "Disk",
                              description: "Free space, and disk activity split by user.",
                              family: .systemSmall) { snapshot, _ in SmallDiskView(snapshot: snapshot) }
    }
}

struct NetworkWidget: Widget {
    var body: some WidgetConfiguration {
        snapshotConfiguration(kind: "WorkloadNetworkSmall", name: "Network",
                              description: "Download and upload speed with 15 minutes of history.",
                              family: .systemSmall) { snapshot, _ in SmallNetworkView(snapshot: snapshot) }
    }
}

struct WhoWidget: Widget {
    var body: some WidgetConfiguration {
        snapshotConfiguration(kind: "WorkloadWhoSmall", name: "Who’s busy",
                              description: "The users using the most CPU right now.",
                              family: .systemSmall) { snapshot, _ in SmallWhoView(snapshot: snapshot) }
    }
}

// MARK: - Previews

#Preview("Workload", as: .systemLarge) { MachineWidget() } timeline: {
    SnapshotEntry(date: Date(), snapshot: SampleData.snapshot(withGuest: true))
}

#Preview("Activity", as: .systemLarge) { ActivityWidget() } timeline: {
    SnapshotEntry(date: Date(), snapshot: SampleData.snapshot())
}

#Preview("Overview", as: .systemMedium) { OverviewWidget() } timeline: {
    SnapshotEntry(date: Date(), snapshot: SampleData.snapshot())
}

#Preview("By user", as: .systemMedium) { ByUserWidget() } timeline: {
    SnapshotEntry(date: Date(), snapshot: SampleData.snapshot(withGuest: true))
}

#Preview("CPU", as: .systemSmall) { CPUWidget() } timeline: {
    SnapshotEntry(date: Date(), snapshot: SampleData.snapshot(withGuest: true))
}

#Preview("Who", as: .systemSmall) { WhoWidget() } timeline: {
    SnapshotEntry(date: Date(), snapshot: SampleData.snapshot())
}
